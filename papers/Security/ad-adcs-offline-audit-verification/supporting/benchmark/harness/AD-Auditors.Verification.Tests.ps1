#requires -Version 5.1
<#
.SYNOPSIS
    Offline Pester 3.4.0 verification harness for Koality-Assured/powershell-scripts AD & ADCS auditors.
.DESCRIPTION
    Executes the 4 real upstream scripts against 100% synthetic corp.example.com fixtures and
    synthetic SIDs (S-1-5-21-1111111111-2222222222-3333333333-*) without touching any live AD domain.
    Records findings and telemetry to logs/part-b-results.json.
#>

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$worktreeRoot = Split-Path -Parent (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent (Split-Path -Parent $here))))
$repoBase = $env:POWERSHELL_SCRIPTS_ROOT
if ([string]::IsNullOrWhiteSpace($repoBase)) {
    $candidates = @(
        (Join-Path $worktreeRoot "scratch\ad-adcs-ext-repos\powershell-scripts"),
        (Join-Path (Split-Path -Parent (Split-Path -Parent $worktreeRoot)) "scratch\ad-adcs-ext-repos\powershell-scripts")
    )
    $repoBase = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
}
if ([string]::IsNullOrWhiteSpace($repoBase) -or -not (Test-Path $repoBase)) {
    throw "Set `$env:POWERSHELL_SCRIPTS_ROOT to a Koality-Assured/powershell-scripts checkout path (or place it under scratch/ad-adcs-ext-repos/powershell-scripts)."
}

$scriptAdcs     = Join-Path $repoBase "PKI\Test-ADCSCertificateTemplates.ps1"
$scriptDeleg    = Join-Path $repoBase "ActiveDirectory\Test-ADKerberosDelegation.ps1"
$scriptSdHolder = Join-Path $repoBase "ActiveDirectory\Test-ADAdminSDHolderDrift.ps1"
$scriptDcSync   = Join-Path $repoBase "ActiveDirectory\Test-DCSyncReplicationRights.ps1"

$logsDir = Join-Path (Split-Path -Parent $here) "logs"
New-Item -ItemType Directory -Force -Path $logsDir | Out-Null

# ---------------------------------------------------------------------------
# Minimal Offline Environment Shims (required only because RSAT AD is absent)
# ---------------------------------------------------------------------------
Add-Type -AssemblyName System.DirectoryServices

if (-not ("Microsoft.ActiveDirectory.Management.ADAccount" -as [type])) {
    Add-Type -TypeDefinition @"
namespace Microsoft.ActiveDirectory.Management {
    public class ADAccount {
        public string sAMAccountName { get; set; }
        public string distinguishedName { get; set; }
        public string[] objectClass { get; set; }
        public int userAccountControl { get; set; }
        public int primaryGroupID { get; set; }
        public object adminCount { get; set; }
        public string[] servicePrincipalName { get; set; }
    }
}
"@
}

if (-not (Get-Module -Name ActiveDirectory)) {
    New-Module -Name ActiveDirectory -ScriptBlock {
        function Get-ADRootDSE { param([string]$Server, $Credential) }
        function Get-ADObject { param($Identity, $SearchBase, $LDAPFilter, $Properties, [string]$Server, $Credential) }
        function Get-ADGroup { param($Filter, $Identity, [string]$Server, $Credential) }
        function Get-ADGroupMember { param($Identity, [switch]$Recursive, [string]$Server, $Credential) }
        function Get-ADUser { param($Identity, $Filter, $Properties, [string]$Server, $Credential) }
        function Get-ADComputer { param($Identity, $Filter, $Properties, [string]$Server, $Credential) }
        function Set-ADAccountControl { param($Identity, $TrustedForDelegation, $AccountNotDelegated, [string]$Server, $Credential) }
        function Set-ADObject { param($Identity, $Replace, $Clear, [string]$Server, $Credential) }
        Export-ModuleMember -Function *
    } | Import-Module -Force
}

# Synthetic Domain Constants (100% synthetic) - stored in $global:AdVerif so Pester 3.4.0 Mock blocks resolve under StrictMode
$global:AdVerif = @{
    DomSidPrefix   = "S-1-5-21-1111111111-2222222222-3333333333"
    DomainDN       = "DC=corp,DC=example,DC=com"
    ConfigDN       = "CN=Configuration,DC=corp,DC=example,DC=com"
    SchemaDN       = "CN=Schema,CN=Configuration,DC=corp,DC=example,DC=com"
    ExpectPatched  = ($env:AUDIT_EXPECT_PATCHED -eq '1')
    Telemetry      = (New-Object System.Collections.Generic.List[PSObject])
    TemplateAclMap = @{}
    AllTemplates   = @()
    DelegAccounts  = @()
}

function Record-Telemetry {
    param(
        [string]$ScenarioId,
        [string]$Auditor,
        [object]$Findings,
        [string]$Notes = ""
    )
    $list = New-Object System.Collections.Generic.List[PSObject]
    if ($null -ne $Findings) {
        foreach ($item in $Findings) {
            if ($null -ne $item) { $list.Add($item) }
        }
    }
    $cids = @($list | ForEach-Object { if ($_.PSObject.Properties['ControlId']) { $_.ControlId } elseif ($_.PSObject.Properties['RightName']) { "$($_.RightName)($($_.RiskLevel))" } })
    $tgts = @($list | ForEach-Object { if ($_.PSObject.Properties['TemplateName']) { $_.TemplateName } elseif ($_.PSObject.Properties['sAMAccountName']) { $_.sAMAccountName } elseif ($_.PSObject.Properties['SID']) { $_.SID } })
    $global:AdVerif.Telemetry.Add([PSCustomObject]@{
        ScenarioId   = $ScenarioId
        Auditor      = $Auditor
        FindingCount = $list.Count
        ControlIds   = $cids
        Targets      = $tgts
        Notes        = $Notes
    })
}

function New-MockTemplate {
    param(
        [string]$Name,
        [int]$NameFlag = 0,
        [int]$EnrollFlag = 0,
        [int]$RaSig = 0,
        [object]$Eku = @('1.3.6.1.5.5.7.3.2'),
        [object]$AppPolicy = $null
    )
    $obj = [PSCustomObject]@{
        name                                  = $Name
        displayName                           = $Name
        distinguishedName                     = "CN=$Name,CN=Certificate Templates,CN=Public Key Services,CN=Services,$($global:AdVerif.ConfigDN)"
        'msPKI-Certificate-Name-Flag'         = $NameFlag
        'msPKI-Enrollment-Flag'               = $EnrollFlag
        'msPKI-RA-Signature'                  = $RaSig
        pKIExtendedKeyUsage                   = $Eku
        'msPKI-Certificate-Application-Policy'= $AppPolicy
    }
    return $obj
}

function New-ShimmedAce {
    param(
        [string]$Sid,
        [string]$Identity,
        [string]$Rights,
        [string]$ObjectTypeGuid = "00000000-0000-0000-0000-000000000000",
        [System.Security.AccessControl.AccessControlType]$AccessControlType = [System.Security.AccessControl.AccessControlType]::Allow
    )
    return [PSCustomObject]@{
        AccessControlType  = $AccessControlType
        SecurityIdentifier = [PSCustomObject]@{ Value = $Sid }
        IdentityReference  = [PSCustomObject]@{ Value = $Identity }
        ActiveDirectoryRights = $Rights
        ObjectType         = [Guid]$ObjectTypeGuid
    }
}

function New-ShimmedAcl {
    param(
        [PSObject[]]$Aces,
        [bool]$AreAccessRulesProtected = $false
    )
    return [PSCustomObject]@{
        Access                  = @($Aces)
        AreAccessRulesProtected = $AreAccessRulesProtected
    }
}

function New-RealADSecurity {
    param(
        [hashtable[]]$Rules = @(),
        [bool]$AreAccessRulesProtected = $false
    )
    $sec = New-Object System.DirectoryServices.ActiveDirectorySecurity
    if ($AreAccessRulesProtected) {
        $sec.SetAccessRuleProtection($true, $false)
    }
    foreach ($r in $Rules) {
        $sid = New-Object System.Security.Principal.SecurityIdentifier($r.Sid)
        $rights = [System.DirectoryServices.ActiveDirectoryRights]$r.Rights
        $act = if ($r.ContainsKey('Type')) { $r.Type } else { [System.Security.AccessControl.AccessControlType]::Allow }
        if ($r.ContainsKey('ObjectType') -and $r.ObjectType) {
            $rule = New-Object System.DirectoryServices.ActiveDirectoryAccessRule($sid, $rights, $act, [Guid]$r.ObjectType)
        } else {
            $rule = New-Object System.DirectoryServices.ActiveDirectoryAccessRule($sid, $rights, $act)
        }
        $sec.AddAccessRule($rule)
    }
    return $sec
}

function New-StubADAccount {
    param(
        [string]$Sam,
        [string]$Dn,
        [int]$Uac,
        [int]$PrimaryGroupId = 515,
        [object]$AdminCount = $null,
        [string[]]$AllowedToDelegateTo = $null,
        [byte[]]$RbcdBytes = $null
    )
    $acc = New-Object Microsoft.ActiveDirectory.Management.ADAccount
    $acc.sAMAccountName = $Sam
    $acc.distinguishedName = $Dn
    $acc.userAccountControl = $Uac
    $acc.primaryGroupID = $PrimaryGroupId
    $acc.adminCount = $AdminCount
    $acc | Add-Member -NotePropertyName 'msDS-AllowedToDelegateTo' -NotePropertyValue $AllowedToDelegateTo -Force
    $acc | Add-Member -NotePropertyName 'msDS-AllowedToActOnBehalfOfOtherIdentity' -NotePropertyValue $RbcdBytes -Force
    return $acc
}

function New-RbcdSecurityDescriptorBytes {
    param([string[]]$TrusteeSids)
    $owner = New-Object System.Security.Principal.SecurityIdentifier("S-1-5-32-544")
    $group = New-Object System.Security.Principal.SecurityIdentifier("S-1-5-32-544")
    $dacl = New-Object System.Security.AccessControl.DiscretionaryAcl($false, $false, 1)
    foreach ($s in $TrusteeSids) {
        $sidObj = New-Object System.Security.Principal.SecurityIdentifier($s)
        $dacl.AddAccess([System.Security.AccessControl.AccessControlType]::Allow, $sidObj, 983551, [System.Security.AccessControl.InheritanceFlags]::None, [System.Security.AccessControl.PropagationFlags]::None)
    }
    $csd = New-Object System.Security.AccessControl.CommonSecurityDescriptor($false, $false, [System.Security.AccessControl.ControlFlags]::DiscretionaryAclPresent, $owner, $group, $null, $dacl)
    $bytes = New-Object byte[] $csd.BinaryLength
    $csd.GetBinaryForm($bytes, 0)
    return ,$bytes
}

Describe "AD & ADCS Escalation Auditors Verification Suite (corp.example.com)" {

    BeforeEach {
        Mock Get-ADRootDSE {
            return [PSCustomObject]@{
                dnsHostName                = "dc01.corp.example.com"
                defaultNamingContext       = $global:AdVerif.DomainDN
                configurationNamingContext = $global:AdVerif.ConfigDN
                schemaNamingContext        = $global:AdVerif.SchemaDN
            }
        }
    }

    Context "Part B1: Test-ADCSCertificateTemplates.ps1 (Runtime Fidelity & StrictMode Bugs)" {

        It "B1a: Real .NET ActiveDirectoryAccessRule ACL fidelity on ESC1-Fidelity" {
            $enrollGuid = "0e10c968-78fb-11d2-90d4-00c04f79dc55"
            $realAcl = New-RealADSecurity -Rules @(
                @{ Sid = "S-1-5-11"; Rights = "ExtendedRight"; ObjectType = $enrollGuid }
            )
            # Need 2 CAs and 2 templates to get past the .Count StrictMode check and reach Get-Acl
            Mock Get-ADObject {
                param($LDAPFilter)
                if ($LDAPFilter -match 'pKIEnrollmentService') {
                    return @(
                        [PSCustomObject]@{ dNSHostName = 'ca01.corp.example.com'; certificateTemplates = @('ESC1-Fidelity', 'Control-Fidelity') },
                        [PSCustomObject]@{ dNSHostName = 'ca02.corp.example.com'; certificateTemplates = @('ESC1-Fidelity') }
                    )
                }
                return @(
                    (New-MockTemplate -Name 'ESC1-Fidelity' -NameFlag 0x00000001 -Eku @('1.3.6.1.5.5.7.3.2')),
                    (New-MockTemplate -Name 'Control-Fidelity' -NameFlag 0 -Eku @('1.3.6.1.5.5.7.3.2'))
                )
            }
            Mock Get-Acl { return $realAcl }

            $res = @(& $scriptAdcs)
            if ($global:AdVerif.ExpectPatched) {
                Record-Telemetry -ScenarioId "B1a-ADCS-RealAclFidelity" -Auditor "Test-ADCSCertificateTemplates" -Findings $res -Notes "Patched: Real ActiveDirectoryAccessRule resolves IdentityReference and flags PKI-ESC-001 (0x00000001 + ...dc55)"
                $res.Count | Should Be 1
                $res[0].ControlId | Should Be 'PKI-ESC-001'
                $res[0].TemplateName | Should Be 'ESC1-Fidelity'
            } else {
                Record-Telemetry -ScenarioId "B1a-ADCS-RealAclFidelity" -Auditor "Test-ADCSCertificateTemplates" -Findings $res -Notes "Real ActiveDirectoryAccessRule throws StrictMode missing SecurityIdentifier inside try/catch -> 0 findings (FN)"
                $res.Count | Should Be 0
            }
        }

        It "B1b: Single CA and single template under Set-StrictMode -Version Latest" {
            $enrollGuid = "0e10c968-78fb-11d2-90d4-00c04f79dc55"
            $soloAcl = if ($global:AdVerif.ExpectPatched) {
                New-RealADSecurity -Rules @(
                    @{ Sid = "S-1-5-11"; Rights = "ExtendedRight"; ObjectType = $enrollGuid }
                )
            } else {
                New-ShimmedAcl -Aces @()
            }
            Mock Get-ADObject {
                param($LDAPFilter)
                if ($LDAPFilter -match 'pKIEnrollmentService') {
                    return [PSCustomObject]@{ dNSHostName = 'ca01.corp.example.com'; certificateTemplates = @('ESC1-Solo') }
                }
                return (New-MockTemplate -Name 'ESC1-Solo' -NameFlag 0x00000001 -Eku @('1.3.6.1.5.5.7.3.2'))
            }
            Mock Get-Acl { return $soloAcl }

            $threw = $false
            $errMsg = ""
            $res = @()
            try {
                $res = @(& $scriptAdcs -WarningAction SilentlyContinue)
            } catch {
                $threw = $true
                $errMsg = $_.Exception.Message
            }
            if ($global:AdVerif.ExpectPatched) {
                Record-Telemetry -ScenarioId "B1b-ADCS-SingleTemplateStrictMode" -Auditor "Test-ADCSCertificateTemplates" -Findings $res -Notes "Patched: Threw=$threw, evaluated single template cleanly (0x00000001)"
                $threw | Should Be $false
                $res.Count | Should Be 1
                $res[0].ControlId | Should Be 'PKI-ESC-001'
            } else {
                Record-Telemetry -ScenarioId "B1b-ADCS-SingleTemplateStrictMode" -Auditor "Test-ADCSCertificateTemplates" -Findings @() -Notes "Threw=$threw ($errMsg)"
                $threw | Should Be $true
                $errMsg | Should Match "Count"
            }
        }
    }

    Context "Part B2: Test-ADCSCertificateTemplates.ps1 (ESC1-ESC9 Edge Cases)" {
        $enrollGuid     = "0e10c968-78fb-11d2-90d4-00c04f79dc55"
        $autoEnrollGuid = "a05b8cc2-17bc-4802-a710-e7c15ab866a2"

        BeforeEach {
            if ($global:AdVerif.ExpectPatched) {
                # Fidelity Mode: 100% real .NET ActiveDirectorySecurity / ActiveDirectoryAccessRule (zero .SecurityIdentifier shims)
                $global:AdVerif.TemplateAclMap = @{
                    "ESC1-Classic"           = New-RealADSecurity -Rules @( @{ Sid = "S-1-5-11"; Rights = "ExtendedRight"; ObjectType = $enrollGuid } )
                    "ESC1-AutoEnroll"        = New-RealADSecurity -Rules @( @{ Sid = "S-1-5-11"; Rights = "ExtendedRight"; ObjectType = $autoEnrollGuid } )
                    "ESC1-ClientSanFlagOnly" = New-RealADSecurity -Rules @( @{ Sid = "S-1-5-11"; Rights = "ExtendedRight"; ObjectType = $enrollGuid } )
                    "ESC1-ManagerApproval"   = New-RealADSecurity -Rules @( @{ Sid = "S-1-5-11"; Rights = "ExtendedRight"; ObjectType = $enrollGuid } )
                    "ESC9-NoSecurityExt"     = New-RealADSecurity -Rules @( @{ Sid = "$($global:AdVerif.DomSidPrefix)-513"; Rights = "ExtendedRight"; ObjectType = $enrollGuid } )
                    "ESC1-AppPolicyOnly"     = New-RealADSecurity -Rules @( @{ Sid = "S-1-5-11"; Rights = "ExtendedRight"; ObjectType = $enrollGuid } )
                    "ESC2-AnyPurpose"        = New-RealADSecurity -Rules @( @{ Sid = "S-1-5-11"; Rights = "ExtendedRight"; ObjectType = $enrollGuid } )
                    "ESC2-EmptyEku"          = New-RealADSecurity -Rules @( @{ Sid = "S-1-5-11"; Rights = "ExtendedRight"; ObjectType = $enrollGuid } )
                    "ESC3-CertAgent"         = New-RealADSecurity -Rules @( @{ Sid = "$($global:AdVerif.DomSidPrefix)-513"; Rights = "ExtendedRight"; ObjectType = $enrollGuid } )
                    "ESC4-DomainUsers"       = New-RealADSecurity -Rules @( @{ Sid = "$($global:AdVerif.DomSidPrefix)-513"; Rights = "WriteDacl" } )
                    "ESC4-AccountOps"        = New-RealADSecurity -Rules @( @{ Sid = "S-1-5-32-548"; Rights = "GenericAll" } )
                    "ESC4-AuthUsers"         = New-RealADSecurity -Rules @( @{ Sid = "S-1-5-11"; Rights = "WriteProperty" } )
                    "ESC4-Unpublished"       = New-RealADSecurity -Rules @( @{ Sid = "S-1-5-11"; Rights = "GenericAll" } )
                    "Hardened-Workstation"   = New-RealADSecurity -Rules @(
                        @{ Sid = "$($global:AdVerif.DomSidPrefix)-512"; Rights = "GenericAll" },
                        @{ Sid = "$($global:AdVerif.DomSidPrefix)-515"; Rights = "ExtendedRight"; ObjectType = $enrollGuid }
                    )
                }
            } else {
                $global:AdVerif.TemplateAclMap = @{
                    "ESC1-Classic"           = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "S-1-5-11" -Identity "NT AUTHORITY\Authenticated Users" -Rights "ExtendedRight" -ObjectTypeGuid $enrollGuid) )
                    "ESC1-AutoEnroll"        = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "S-1-5-11" -Identity "NT AUTHORITY\Authenticated Users" -Rights "ExtendedRight" -ObjectTypeGuid $autoEnrollGuid) )
                    "ESC1-ClientSanFlagOnly" = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "S-1-5-11" -Identity "NT AUTHORITY\Authenticated Users" -Rights "ExtendedRight" -ObjectTypeGuid $enrollGuid) )
                    "ESC1-ManagerApproval"   = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "S-1-5-11" -Identity "NT AUTHORITY\Authenticated Users" -Rights "ExtendedRight" -ObjectTypeGuid $enrollGuid) )
                    "ESC9-NoSecurityExt"     = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "$($global:AdVerif.DomSidPrefix)-513" -Identity "CORP\Domain Users" -Rights "ExtendedRight" -ObjectTypeGuid $enrollGuid) )
                    "ESC1-AppPolicyOnly"     = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "S-1-5-11" -Identity "NT AUTHORITY\Authenticated Users" -Rights "ExtendedRight" -ObjectTypeGuid $enrollGuid) )
                    "ESC2-AnyPurpose"        = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "S-1-5-11" -Identity "NT AUTHORITY\Authenticated Users" -Rights "ExtendedRight" -ObjectTypeGuid $enrollGuid) )
                    "ESC2-EmptyEku"          = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "S-1-5-11" -Identity "NT AUTHORITY\Authenticated Users" -Rights "ExtendedRight" -ObjectTypeGuid $enrollGuid) )
                    "ESC3-CertAgent"         = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "$($global:AdVerif.DomSidPrefix)-513" -Identity "CORP\Domain Users" -Rights "ExtendedRight" -ObjectTypeGuid $enrollGuid) )
                    "ESC4-DomainUsers"       = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "$($global:AdVerif.DomSidPrefix)-513" -Identity "CORP\Domain Users" -Rights "WriteDacl") )
                    "ESC4-AccountOps"        = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "S-1-5-32-548" -Identity "BUILTIN\Account Operators" -Rights "GenericAll") )
                    "ESC4-AuthUsers"         = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "S-1-5-11" -Identity "NT AUTHORITY\Authenticated Users" -Rights "WriteProperty") )
                    "ESC4-Unpublished"       = New-ShimmedAcl -Aces @( (New-ShimmedAce -Sid "S-1-5-11" -Identity "NT AUTHORITY\Authenticated Users" -Rights "GenericAll") )
                    "Hardened-Workstation"   = New-ShimmedAcl -Aces @(
                        (New-ShimmedAce -Sid "$($global:AdVerif.DomSidPrefix)-512" -Identity "CORP\Domain Admins" -Rights "GenericAll"),
                        (New-ShimmedAce -Sid "$($global:AdVerif.DomSidPrefix)-515" -Identity "CORP\Domain Computers" -Rights "ExtendedRight" -ObjectTypeGuid $enrollGuid)
                    )
                }
            }

            $global:AdVerif.AllTemplates = @(
                (New-MockTemplate -Name "ESC1-Classic"           -NameFlag 0x00000001 -EnrollFlag 0       -Eku @('1.3.6.1.5.5.7.3.2')),
                (New-MockTemplate -Name "ESC1-AutoEnroll"        -NameFlag 0x00000001 -EnrollFlag 0       -Eku @('1.3.6.1.5.5.7.3.2')),
                (New-MockTemplate -Name "ESC1-ClientSanFlagOnly" -NameFlag 0x00010000 -EnrollFlag 0       -Eku @('1.3.6.1.5.5.7.3.2')),
                (New-MockTemplate -Name "ESC1-ManagerApproval"   -NameFlag 0x00000001 -EnrollFlag 0x2     -Eku @('1.3.6.1.5.5.7.3.2')),
                (New-MockTemplate -Name "ESC9-NoSecurityExt"     -NameFlag 0          -EnrollFlag 0x80000 -Eku @('1.3.6.1.5.5.7.3.2')),
                (New-MockTemplate -Name "ESC1-AppPolicyOnly"     -NameFlag 0x00000001 -EnrollFlag 0       -Eku $null -AppPolicy @('1.3.6.1.5.5.7.3.2')),
                (New-MockTemplate -Name "ESC2-AnyPurpose"        -NameFlag 0          -EnrollFlag 0       -Eku @('2.5.29.37.0')),
                (New-MockTemplate -Name "ESC2-EmptyEku"          -NameFlag 0          -EnrollFlag 0       -Eku @()),
                (New-MockTemplate -Name "ESC3-CertAgent"         -NameFlag 0          -EnrollFlag 0       -Eku @('1.3.6.1.4.1.311.20.2.1')),
                (New-MockTemplate -Name "ESC4-DomainUsers"       -NameFlag 0          -EnrollFlag 0       -Eku @('1.3.6.1.5.5.7.3.2')),
                (New-MockTemplate -Name "ESC4-AccountOps"        -NameFlag 0          -EnrollFlag 0       -Eku @('1.3.6.1.5.5.7.3.2')),
                (New-MockTemplate -Name "ESC4-AuthUsers"         -NameFlag 0          -EnrollFlag 0       -Eku @('1.3.6.1.5.5.7.3.2')),
                (New-MockTemplate -Name "ESC4-Unpublished"       -NameFlag 0          -EnrollFlag 0       -Eku @('1.3.6.1.5.5.7.3.2')),
                (New-MockTemplate -Name "Hardened-Workstation"   -NameFlag 0          -EnrollFlag 0x20    -Eku @('1.3.6.1.5.5.7.3.2'))
            )

            Mock Get-ADObject {
                param($LDAPFilter)
                if ($LDAPFilter -match 'pKIEnrollmentService') {
                    return @(
                        [PSCustomObject]@{
                            dNSHostName = 'ca01.corp.example.com'
                            certificateTemplates = @(
                                'ESC1-Classic', 'ESC1-AutoEnroll', 'ESC1-ClientSanFlagOnly',
                                'ESC1-ManagerApproval', 'ESC9-NoSecurityExt',
                                'ESC1-AppPolicyOnly', 'ESC2-AnyPurpose', 'ESC2-EmptyEku',
                                'ESC3-CertAgent', 'ESC4-DomainUsers', 'ESC4-AccountOps',
                                'ESC4-AuthUsers', 'Hardened-Workstation'
                            )
                        },
                        [PSCustomObject]@{
                            dNSHostName = 'ca02.corp.example.com'
                            certificateTemplates = @('Hardened-Workstation')
                        }
                    )
                }
                return $global:AdVerif.AllTemplates
            }

            Mock Get-Acl {
                param($Path)
                $m = [regex]::Match($Path, 'CN=([^,]+),CN=Certificate Templates')
                if ($m.Success) {
                    $name = $m.Groups[1].Value
                    return $global:AdVerif.TemplateAclMap[$name]
                }
                return (New-ShimmedAcl -Aces @())
            }
        }

        It "B2-B10: Evaluates PublishedOnly=$true across ESC1-ESC9 & benign controls" {
            $findings = @(& $scriptAdcs -PublishedOnly $true)
            Record-Telemetry -ScenarioId "B2-B10-ADCS-Published" -Auditor "Test-ADCSCertificateTemplates" -Findings $findings

            # TN: Manager approval mitigates ESC1
            @($findings | Where-Object { $_.TemplateName -eq 'ESC1-ManagerApproval' }).Count | Should Be 0
            # TP: ESC2 AnyPurpose & EmptyEku
            @($findings | Where-Object { $_.TemplateName -eq 'ESC2-AnyPurpose' -and $_.ControlId -eq 'PKI-ESC-002' }).Count | Should Be 1
            @($findings | Where-Object { $_.TemplateName -eq 'ESC2-EmptyEku' -and $_.ControlId -eq 'PKI-ESC-002' }).Count | Should Be 1
            # TP: ESC3 Cert Request Agent
            @($findings | Where-Object { $_.TemplateName -eq 'ESC3-CertAgent' -and $_.ControlId -eq 'PKI-ESC-003' }).Count | Should Be 1
            # TP: ESC4 Domain Users & Authenticated Users
            @($findings | Where-Object { $_.TemplateName -eq 'ESC4-DomainUsers' -and $_.ControlId -eq 'PKI-ESC-004' }).Count | Should Be 1
            @($findings | Where-Object { $_.TemplateName -eq 'ESC4-AuthUsers' -and $_.ControlId -eq 'PKI-ESC-004' }).Count | Should Be 1

            if ($global:AdVerif.ExpectPatched) {
                # Patched TP: CT_FLAG_ENROLLEE_SUPPLIES_SUBJECT (0x00000001) with Certificate-Enrollment (...dc55)
                @($findings | Where-Object { $_.TemplateName -eq 'ESC1-Classic' -and $_.ControlId -eq 'PKI-ESC-001' }).Count | Should Be 1
                # Patched TP: CT_FLAG_ENROLLEE_SUPPLIES_SUBJECT (0x00000001) with Certificate-AutoEnrollment (a05b8cc2-...)
                @($findings | Where-Object { $_.TemplateName -eq 'ESC1-AutoEnroll' -and $_.ControlId -eq 'PKI-ESC-001' }).Count | Should Be 1
                # Patched TN: 0x00010000 (CT_FLAG_ENROLLEE_SUPPLIES_SUBJECT_ALT_NAME) alone is ignored by CA per [MS-WCCE]
                @($findings | Where-Object { $_.TemplateName -eq 'ESC1-ClientSanFlagOnly' }).Count | Should Be 0
                # Patched TP: CT_FLAG_NO_SECURITY_EXTENSION (ESC9)
                @($findings | Where-Object { $_.TemplateName -eq 'ESC9-NoSecurityExt' -and $_.ControlId -eq 'PKI-ESC-009' }).Count | Should Be 1
                # Patched TP: msPKI-Certificate-Application-Policy fallback without @($null) trap
                @($findings | Where-Object { $_.TemplateName -eq 'ESC1-AppPolicyOnly' -and $_.ControlId -eq 'PKI-ESC-001' }).Count | Should Be 1
                # Patched TP: Account Operators (S-1-5-32-548) included in LOW_PRIV_SIDS
                @($findings | Where-Object { $_.TemplateName -eq 'ESC4-AccountOps' -and $_.ControlId -eq 'PKI-ESC-004' }).Count | Should Be 1
            } else {
                # Baseline FN: checks 0x00010000 instead of 0x00000001 -> misses ESC1-Classic & ESC1-AutoEnroll
                @($findings | Where-Object { $_.TemplateName -eq 'ESC1-Classic' }).Count | Should Be 0
                @($findings | Where-Object { $_.TemplateName -eq 'ESC1-AutoEnroll' }).Count | Should Be 0
                # Baseline FP: falsely flags 0x00010000 alone (CT_FLAG_ENROLLEE_SUPPLIES_SUBJECT_ALT_NAME) as PKI-ESC-001
                @($findings | Where-Object { $_.TemplateName -eq 'ESC1-ClientSanFlagOnly' -and $_.ControlId -eq 'PKI-ESC-001' }).Count | Should Be 1
                # Baseline FN: CT_FLAG_NO_SECURITY_EXTENSION (ESC9) not implemented
                @($findings | Where-Object { $_.TemplateName -eq 'ESC9-NoSecurityExt' }).Count | Should Be 0
                # Baseline FN: msPKI-Certificate-Application-Policy ignored & @($null).Count -eq 1
                @($findings | Where-Object { $_.TemplateName -eq 'ESC1-AppPolicyOnly' }).Count | Should Be 0
                # Baseline FN: Account Operators (S-1-5-32-548) not in LOW_PRIV_SIDS
                @($findings | Where-Object { $_.TemplateName -eq 'ESC4-AccountOps' }).Count | Should Be 0
            }

            # Excluded when PublishedOnly=$true
            @($findings | Where-Object { $_.TemplateName -eq 'ESC4-Unpublished' }).Count | Should Be 0
            # TN: Benign hardened template
            @($findings | Where-Object { $_.TemplateName -eq 'Hardened-Workstation' }).Count | Should Be 0
        }

        It "B9b: Evaluates PublishedOnly=$false and catches ESC4-Unpublished" {
            $findings = @(& $scriptAdcs -PublishedOnly $false)
            Record-Telemetry -ScenarioId "B9b-ADCS-UnpublishedIncluded" -Auditor "Test-ADCSCertificateTemplates" -Findings @($findings | Where-Object { $_.TemplateName -eq 'ESC4-Unpublished' })
            @($findings | Where-Object { $_.TemplateName -eq 'ESC4-Unpublished' -and $_.ControlId -eq 'PKI-ESC-004' }).Count | Should Be 1
        }
    }

    Context "Part B3: Test-ADKerberosDelegation.ps1 (Unconstrained, Constrained S4U2Self, RBCD, NOT_DELEGATED)" {

        BeforeEach {
            $rbcdBytes = New-RbcdSecurityDescriptorBytes -TrusteeSids @("$($global:AdVerif.DomSidPrefix)-1104")
            $global:AdVerif.DelegAccounts = @(
                (New-StubADAccount -Sam "SRV-APP01$" -Dn "CN=SRV-APP01,OU=Servers,$($global:AdVerif.DomainDN)" -Uac 0x81000 -PrimaryGroupId 515),
                (New-StubADAccount -Sam "DC01$" -Dn "CN=DC01,OU=Domain Controllers,$($global:AdVerif.DomainDN)" -Uac 0x82000 -PrimaryGroupId 516),
                (New-StubADAccount -Sam "svc-web-s4u" -Dn "CN=svc-web-s4u,OU=Services,$($global:AdVerif.DomainDN)" -Uac 0x01000200 -PrimaryGroupId 513 -AllowedToDelegateTo @('ldap/dc01.corp.example.com', 'cifs/fs01.corp.example.com')),
                (New-StubADAccount -Sam "svc-kerb-only" -Dn "CN=svc-kerb-only,OU=Services,$($global:AdVerif.DomainDN)" -Uac 0x00000200 -PrimaryGroupId 513 -AllowedToDelegateTo @('http/intranet.corp.example.com')),
                (New-StubADAccount -Sam "SRV-RBCD01$" -Dn "CN=SRV-RBCD01,OU=Servers,$($global:AdVerif.DomainDN)" -Uac 0x1000 -PrimaryGroupId 515 -RbcdBytes $rbcdBytes),
                (New-StubADAccount -Sam "adm-unprotected" -Dn "CN=adm-unprotected,OU=Admins,$($global:AdVerif.DomainDN)" -Uac 0x200 -PrimaryGroupId 513 -AdminCount 1),
                (New-StubADAccount -Sam "adm-protected" -Dn "CN=adm-protected,OU=Admins,$($global:AdVerif.DomainDN)" -Uac 0x100200 -PrimaryGroupId 513 -AdminCount 1)
            )

            Mock Get-ADObject {
                param($LDAPFilter)
                $m = [regex]::Match($LDAPFilter, 'sAMAccountName=([^)]+)')
                if ($m.Success) {
                    $targetSam = $m.Groups[1].Value
                    return @($global:AdVerif.DelegAccounts | Where-Object { $_.sAMAccountName -eq $targetSam })
                }
                if ($LDAPFilter -match 'objectClass=computer') {
                    return @($global:AdVerif.DelegAccounts | Where-Object { $_.sAMAccountName -like '*$' })
                }
                return @($global:AdVerif.DelegAccounts | Where-Object { $_.sAMAccountName -notlike '*$' })
            }
        }

        It "B11a-B14: Domain sweep evaluates user and computer delegation postures" {
            $findings = @(& $scriptDeleg -IncludeRBCD)

            # TP: Constrained S4U2Self on svc-web-s4u
            @($findings | Where-Object { $_.sAMAccountName -eq 'svc-web-s4u' -and $_.ControlId -eq 'AD-DELEG-002' }).Count | Should Be 1
            # TN: Kerberos-only constrained delegation (no S4U2Self)
            @($findings | Where-Object { $_.sAMAccountName -eq 'svc-kerb-only' }).Count | Should Be 0
            # TP: Admin missing NOT_DELEGATED
            @($findings | Where-Object { $_.sAMAccountName -eq 'adm-unprotected' -and $_.ControlId -eq 'AD-DELEG-003' }).Count | Should Be 1
            # TN: Admin with NOT_DELEGATED
            @($findings | Where-Object { $_.sAMAccountName -eq 'adm-protected' }).Count | Should Be 0
            # TN: Domain Controller spared from unconstrained delegation finding
            @($findings | Where-Object { $_.sAMAccountName -eq 'DC01$' }).Count | Should Be 0

            if ($global:AdVerif.ExpectPatched) {
                Record-Telemetry -ScenarioId "B11a-B14-Delegation-DomainSweep" -Auditor "Test-ADKerberosDelegation" -Findings $findings -Notes "Patched: Both user and computer LDAP filters execute; catches SRV-APP01$ and SRV-RBCD01$ while sparing DC01$"
                @($findings | Where-Object { $_.sAMAccountName -eq 'SRV-APP01$' -and $_.ControlId -eq 'AD-DELEG-001' }).Count | Should Be 1
                $rbcdSweep = @($findings | Where-Object { $_.sAMAccountName -eq 'SRV-RBCD01$' -and $_.ControlId -eq 'AD-DELEG-004' })
                $rbcdSweep.Count | Should Be 1
                $rbcdSweep[0].ObservedValue | Should Match "$($global:AdVerif.DomSidPrefix)-1104"
            } else {
                Record-Telemetry -ScenarioId "B11a-B14-Delegation-DomainSweep" -Auditor "Test-ADKerberosDelegation" -Findings $findings -Notes "Computer LDAP filter silently dropped by PowerShell comma precedence over -f operator"
                # FN Bug proven: Unconstrained non-DC & RBCD computers completely skipped in domain-wide sweep
                @($findings | Where-Object { $_.sAMAccountName -eq 'SRV-APP01$' }).Count | Should Be 0
                @($findings | Where-Object { $_.sAMAccountName -eq 'SRV-RBCD01$' }).Count | Should Be 0
            }
        }

        It "B11b-B13b: -Identity mode exercises computer unconstrained (TP), DC exclusion (TN), and RBCD CommonSecurityDescriptor (TP)" {
            $fApp  = @(& $scriptDeleg -Identity 'SRV-APP01$' -IncludeRBCD)
            $fDc   = @(& $scriptDeleg -Identity 'DC01$' -IncludeRBCD)
            $fRbcd = @(& $scriptDeleg -Identity 'SRV-RBCD01$' -IncludeRBCD)
            $combined = @($fApp) + @($fDc) + @($fRbcd)
            Record-Telemetry -ScenarioId "B11b-B13b-Delegation-ByIdentity" -Auditor "Test-ADKerberosDelegation" -Findings $combined

            @($fApp | Where-Object { $_.ControlId -eq 'AD-DELEG-001' }).Count | Should Be 1
            @($fDc).Count | Should Be 0
            @($fRbcd | Where-Object { $_.ControlId -eq 'AD-DELEG-004' }).Count | Should Be 1
            $fRbcd[0].ObservedValue | Should Match "$($global:AdVerif.DomSidPrefix)-1104"
        }
    }

    Context "Part B4: Test-ADAdminSDHolderDrift.ps1 (AdminSDHolder DACL & Orphaned adminCount=1)" {

        It "B15a: Real .NET ActiveDirectoryAccessRule on AdminSDHolder DACL" {
            $realAdminSdAcl = New-RealADSecurity -Rules @(
                @{ Sid = "S-1-5-18"; Rights = "GenericAll" },
                @{ Sid = "$($global:AdVerif.DomSidPrefix)-1201"; Rights = "WriteDacl" }
            )
            Mock Get-Acl { return $realAdminSdAcl }
            Mock Get-ADGroup { return $null }
            Mock Get-ADObject { return @() }

            $findings = @(& $scriptSdHolder -WarningAction SilentlyContinue)
            if ($global:AdVerif.ExpectPatched) {
                Record-Telemetry -ScenarioId "B15a-AdminSDHolder-RealAclFidelity" -Auditor "Test-ADAdminSDHolderDrift" -Findings $findings -Notes "Patched: Real ActiveDirectoryAccessRule resolves IdentityReference and flags AD-SDPROP-001"
                $findings.Count | Should Be 1
                $findings[0].ControlId | Should Be 'AD-SDPROP-001'
                $findings[0].ObservedValue | Should Match "$($global:AdVerif.DomSidPrefix)-1201"
            } else {
                Record-Telemetry -ScenarioId "B15a-AdminSDHolder-RealAclFidelity" -Auditor "Test-ADAdminSDHolderDrift" -Findings $findings -Notes "Real ActiveDirectoryAccessRule lacks .SecurityIdentifier -> DACL audit skips with warning -> 0 findings (FN)"
                $findings.Count | Should Be 0
            }
        }

        It "B15b-B16: AdminSDHolder anomalous ACE + orphaned adminCount=1 while sparing direct & nested protected users" {
            if ($global:AdVerif.ExpectPatched) {
                # Fidelity Mode: 100% real .NET ActiveDirectorySecurity (zero .SecurityIdentifier shims)
                $global:AdVerif.AdminSdAcl = New-RealADSecurity -Rules @(
                    @{ Sid = "S-1-5-18"; Rights = "GenericAll" },
                    @{ Sid = "$($global:AdVerif.DomSidPrefix)-512"; Rights = "GenericAll" },
                    @{ Sid = "$($global:AdVerif.DomSidPrefix)-1201"; Rights = "WriteDacl" }
                )
                $global:AdVerif.OrphanAcl = New-RealADSecurity -Rules @() -AreAccessRulesProtected $true
            } else {
                $global:AdVerif.AdminSdAcl = New-ShimmedAcl -Aces @(
                    (New-ShimmedAce -Sid "S-1-5-18" -Identity "NT AUTHORITY\SYSTEM" -Rights "GenericAll"),
                    (New-ShimmedAce -Sid "$($global:AdVerif.DomSidPrefix)-512" -Identity "CORP\Domain Admins" -Rights "GenericAll"),
                    (New-ShimmedAce -Sid "$($global:AdVerif.DomSidPrefix)-1201" -Identity "CORP\rogue-backdoor" -Rights "WriteDacl")
                )
                $global:AdVerif.OrphanAcl = New-ShimmedAcl -Aces @() -AreAccessRulesProtected $true
            }

            Mock Get-Acl {
                param($Path)
                if ($Path -match 'CN=AdminSDHolder') { return $global:AdVerif.AdminSdAcl }
                return $global:AdVerif.OrphanAcl
            }
            Mock Get-ADGroup {
                param($Filter)
                if ($Filter -match "Name -eq 'Domain Admins'") {
                    return [PSCustomObject]@{ DistinguishedName = "CN=Domain Admins,CN=Users,$($global:AdVerif.DomainDN)" }
                }
                if ($Filter -match "Name -eq 'Administrators'") {
                    return [PSCustomObject]@{ DistinguishedName = "CN=Administrators,CN=Builtin,$($global:AdVerif.DomainDN)" }
                }
                return $null
            }
            Mock Get-ADGroupMember {
                param($Identity)
                if ($Identity -match 'Domain Admins') {
                    return @([PSCustomObject]@{ distinguishedName = "CN=adm-active,OU=Admins,$($global:AdVerif.DomainDN)" })
                }
                if ($Identity -match 'Administrators') {
                    return @([PSCustomObject]@{ distinguishedName = "CN=adm-nested,OU=Admins,$($global:AdVerif.DomainDN)" })
                }
                return @()
            }
            Mock Get-ADObject {
                return @(
                    [PSCustomObject]@{ sAMAccountName = 'adm-active'; distinguishedName = "CN=adm-active,OU=Admins,$($global:AdVerif.DomainDN)"; adminCount = 1; objectClass = 'user' },
                    [PSCustomObject]@{ sAMAccountName = 'adm-nested'; distinguishedName = "CN=adm-nested,OU=Admins,$($global:AdVerif.DomainDN)"; adminCount = 1; objectClass = 'user' },
                    [PSCustomObject]@{ sAMAccountName = 'jdoe-orphan'; distinguishedName = "CN=jdoe-orphan,OU=Users,$($global:AdVerif.DomainDN)"; adminCount = 1; objectClass = 'user' }
                )
            }

            $findings = @(& $scriptSdHolder)
            $modeLabel = if ($global:AdVerif.ExpectPatched) { "B15b-B16-AdminSDHolder-RealAclFidelity" } else { "B15b-B16-AdminSDHolder-Shimmed" }
            Record-Telemetry -ScenarioId $modeLabel -Auditor "Test-ADAdminSDHolderDrift" -Findings $findings

            # TP: Anomalous AdminSDHolder ACE (and no FP on SYSTEM / Domain Admins)
            $daclFindings = @($findings | Where-Object { $_.ControlId -eq 'AD-SDPROP-001' })
            $daclFindings.Count | Should Be 1
            if ($global:AdVerif.ExpectPatched) {
                $daclFindings[0].ObservedValue | Should Match "$($global:AdVerif.DomSidPrefix)-1201"
            } else {
                $daclFindings[0].ObservedValue | Should Match 'rogue-backdoor'
            }
            # TP: Orphaned adminCount=1
            $orphanFindings = @($findings | Where-Object { $_.ControlId -eq 'AD-SDPROP-002' })
            $orphanFindings.Count | Should Be 1
            $orphanFindings[0].sAMAccountName | Should Be 'jdoe-orphan'
            $orphanFindings[0].ObservedValue | Should Match 'InheritanceBroken: True'
            # TN: Healthy direct & nested admins spared
            ($findings | Where-Object { $_.sAMAccountName -in @('adm-active', 'adm-nested') }).Count | Should Be 0
        }
    }

    Context "Part B5: Test-DCSyncReplicationRights.ps1 (DCSync, Incomplete, Defaults, Deny ACE FP)" {
        $guidGetChanges              = "1131f6aa-9c07-11d1-f79f-00c04fc2dcd2"
        $guidGetChangesAll           = "1131f6ad-9c07-11d1-f79f-00c04fc2dcd2"
        $guidGetChangesInFilteredSet = "89e95b76-444d-4c62-991a-0facbeda640c"

        BeforeEach {
            Mock Get-ADObject {
                param($Identity)
                return [PSCustomObject]@{ distinguishedName = $Identity }
            }
        }

        It "B17-B20: Detects full DCSync, partial Get-Changes, Filtered-Set, excludes default DC/SYSTEM/DA, and checks Deny-ACE handling" {
            $global:AdVerif.DcSyncDomainAcl = New-RealADSecurity -Rules @(
                # Legitimate defaults (should be excluded)
                @{ Sid = "S-1-5-9"; Rights = "ExtendedRight"; ObjectType = $guidGetChanges },
                @{ Sid = "S-1-5-18"; Rights = "GenericAll" },
                @{ Sid = "$($global:AdVerif.DomSidPrefix)-516"; Rights = "ExtendedRight"; ObjectType = $guidGetChangesAll },
                @{ Sid = "$($global:AdVerif.DomSidPrefix)-512"; Rights = "ExtendedRight"; ObjectType = $guidGetChangesAll },
                # Full DCSync attacker (-1301)
                @{ Sid = "$($global:AdVerif.DomSidPrefix)-1301"; Rights = "ExtendedRight"; ObjectType = $guidGetChanges },
                @{ Sid = "$($global:AdVerif.DomSidPrefix)-1301"; Rights = "ExtendedRight"; ObjectType = $guidGetChangesAll },
                # Incomplete DCSync (-1302) - only DS-Replication-Get-Changes (1131f6aa-...)
                @{ Sid = "$($global:AdVerif.DomSidPrefix)-1302"; Rights = "ExtendedRight"; ObjectType = $guidGetChanges },
                # Filtered-Set replication (-1303) - only DS-Replication-Get-Changes-In-Filtered-Set (89e95b76-...)
                @{ Sid = "$($global:AdVerif.DomSidPrefix)-1303"; Rights = "ExtendedRight"; ObjectType = $guidGetChangesInFilteredSet },
                # Explicit DENY ACE (-1399)
                @{ Sid = "$($global:AdVerif.DomSidPrefix)-1399"; Rights = "ExtendedRight"; ObjectType = $guidGetChangesAll; Type = [System.Security.AccessControl.AccessControlType]::Deny }
            )
            Mock Get-Acl { return $global:AdVerif.DcSyncDomainAcl }

            $findings = @(& $scriptDcSync -Partition Domain)
            Record-Telemetry -ScenarioId "B17-B20-DCSync" -Auditor "Test-DCSyncReplicationRights" -Findings $findings

            # TN: Default principals excluded
            @($findings | Where-Object { $_.SID -in @('S-1-5-9', 'S-1-5-18', "$($global:AdVerif.DomSidPrefix)-516", "$($global:AdVerif.DomSidPrefix)-512") }).Count | Should Be 0
            # TP: Full DCSync (-1301) -> 2 findings (1 Critical Get-Changes-All + 1 Get-Changes)
            $full = @($findings | Where-Object { $_.SID -eq "$($global:AdVerif.DomSidPrefix)-1301" })
            $full.Count | Should Be 2
            @($full | Where-Object { $_.RiskLevel -eq 'Critical' -and $_.RightName -eq 'DS-Replication-Get-Changes-All' }).Count | Should Be 1

            $partial = @($findings | Where-Object { $_.SID -eq "$($global:AdVerif.DomSidPrefix)-1302" })
            $partial.Count | Should Be 1

            $filtered = @($findings | Where-Object { $_.SID -eq "$($global:AdVerif.DomSidPrefix)-1303" })
            $filtered.Count | Should Be 1

            $denyFp = @($findings | Where-Object { $_.SID -eq "$($global:AdVerif.DomSidPrefix)-1399" })
            if ($global:AdVerif.ExpectPatched) {
                # Patched: true AD Schema GUID classifications + Deny ACE ignored
                @($full | Where-Object { $_.RiskLevel -eq 'High' -and $_.RightName -eq 'DS-Replication-Get-Changes' }).Count | Should Be 1
                $partial[0].RightName | Should Be 'DS-Replication-Get-Changes'
                $partial[0].RiskLevel | Should Be 'High'
                $filtered[0].RightName | Should Be 'DS-Replication-Get-Changes-In-Filtered-Set'
                $filtered[0].RiskLevel | Should Be 'Medium'
                $denyFp.Count | Should Be 0
            } else {
                # Baseline Bug proven: 1131f6aa & 89e95b76 are swapped -> 1131f6aa misclassified as In-Filtered-Set (Medium), 89e95b76 as Get-Changes (High)
                @($full | Where-Object { $_.RiskLevel -eq 'Medium' -and $_.RightName -eq 'DS-Replication-Get-Changes-In-Filtered-Set' }).Count | Should Be 1
                $partial[0].RightName | Should Be 'DS-Replication-Get-Changes-In-Filtered-Set'
                $partial[0].RiskLevel | Should Be 'Medium'
                $filtered[0].RightName | Should Be 'DS-Replication-Get-Changes'
                $filtered[0].RiskLevel | Should Be 'High'
                # Baseline FP Bug proven: Deny ACE (-1399) reported as Critical
                $denyFp.Count | Should Be 1
                $denyFp[0].AccessControlType | Should Be 'Deny'
                $denyFp[0].RiskLevel | Should Be 'Critical'
            }
        }

        It "B19b: ExcludeDefaultPrincipals=$false surfaces default principals as Low risk" {
            $global:AdVerif.DcSyncIncludeAcl = New-RealADSecurity -Rules @(
                @{ Sid = "$($global:AdVerif.DomSidPrefix)-516"; Rights = "ExtendedRight"; ObjectType = $guidGetChangesAll }
            )
            Mock Get-Acl { return $global:AdVerif.DcSyncIncludeAcl }

            $findings = @(& $scriptDcSync -Partition Domain -ExcludeDefaultPrincipals $false)
            Record-Telemetry -ScenarioId "B19b-DCSync-IncludeDefaults" -Auditor "Test-DCSyncReplicationRights" -Findings $findings
            $findings.Count | Should Be 1
            $findings[0].IsDefaultPrincipal | Should Be $true
            $findings[0].RiskLevel | Should Be 'Low'
        }
    }
}

# Persist telemetry after Pester completes Describe block
$telemetryFileName = if ($global:AdVerif.ExpectPatched) { "part-b-patched-telemetry.json" } else { "part-b-telemetry.json" }
$telemetryJson = $global:AdVerif.Telemetry | ConvertTo-Json -Depth 5
[System.IO.File]::WriteAllText((Join-Path $logsDir $telemetryFileName), $telemetryJson, (New-Object System.Text.UTF8Encoding($false)))
