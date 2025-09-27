param(
    [Parameter(Mandatory=$true)]
    [string]$Action,
    [Parameter(Mandatory=$false)]
    [string[]]$params
)

# Define the path for the error log file
$errorLogPath = "C:\errorLog.txt"

# Ensure the error log directory exists
if (-not (Test-Path (Split-Path $errorLogPath))) {
    New-Item -ItemType Directory -Path (Split-Path $errorLogPath) -Force
}

# Function to log errors to a file
function LogErrorToFile {
    param (
        [string]$errorMessage
    )
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $errorEntry = "$timestamp - $errorMessage"
    Add-Content -Path $errorLogPath -Value $errorEntry
}

# Usage function to display example usage of each command
function usage {
    $usageText = @"
Usage Examples:

1. Create a Child Domain and Promote to Domain Controller:

   script.ps1 -Action CreateDomainAndDC -params "organization.local", "tech", "Temp@123", "Administrator", "Pass@123", "10.100.10.142"

2. Remove Domain Controller and Delete Domain:
   script.ps1  -Action DemoteAndRemoveChildDomain -params "exec.tech.organization.local", "tech.organization.local", "Pass@123", "organization\Administrator", "Pass@123"

3. Create an Organizational Unit (OU):
   script.ps1 -Action CreateOU -params "Sales", "DC=fin,DC=organization,DC=local"

4. Delete an OU:
   script.ps1 -Action DeleteOU -params "Sales", "DC=fin,DC=organization,DC=local"

5. Create a New User:
   script.ps1 -Action CreateUser -params "user","Temp@1234","admin","user@example.com","OU=Mars,DC=fin,DC=organization,DC=local"
   or
   script.ps1 -Action CreateUser -params "user","Temp@1234","admin","user@example.com"

6. Delete a User:
    script.ps1 -Action DeleteUser -params "user"

7. Add a Group:
    script.ps1 -Action AddGroup -params "SalesTeam"

8. Delete a Group:
    script.ps1 -Action DeleteGroup -params "SalesTeam"

"@

    Write-Host $usageText
}

function CreateDomainAndDC {
    param (
        [string]$rootDomainName,
        [string]$childDomainName,
        [string]$safeModeAdminPassword,
        [string]$rootAdminUsername,
        [string]$rootAdminPassword,
        [string]$dnsIPAddress,
        [string]$interfaceAlias = "Ethernet"
    )

    try {
        LogErrorToFile "Starting child domain creation: $childDomainName.$rootDomainName"

        # 1. Validate network interface
        $iface = Get-NetAdapter -Name $interfaceAlias -ErrorAction Stop
        LogErrorToFile "Using interface: $($iface.Name)"

        # 2. Ping DNS server before applying
        if (-not (Test-Connection -ComputerName $dnsIPAddress -Count 2 -Quiet)) {
            throw "DNS server $dnsIPAddress is unreachable."
        }
        LogErrorToFile "Verified DNS server $dnsIPAddress is reachable"

        # 3. Set DNS server on interface
        Set-DnsClientServerAddress -InterfaceAlias $interfaceAlias -ServerAddresses $dnsIPAddress -ErrorAction Stop
        LogErrorToFile "Configured DNS server on $interfaceAlias"

        # 4. Disable IPv6
        Disable-NetAdapterBinding -Name "*" -ComponentID ms_tcpip6

        # 5. Ping Domain Name before deployment
        if (-not (Test-Connection -ComputerName $rootDomainName -Count 4 -Quiet)) {
            throw "DNS server $rootDomainName is unreachable."
        }
        LogErrorToFile "Verified DNS server $rootDomainName is reachable"

        # 5. Install required features
        Install-WindowsFeature -Name AD-Domain-Services, DNS -IncludeManagementTools -ErrorAction Stop
        LogErrorToFile "Installed AD DS and DNS roles"

        # 7. Convert credentials
        $secureSafeModePwd   = ConvertTo-SecureString $safeModeAdminPassword -AsPlainText -Force
        $secureRootAdminPwd  = ConvertTo-SecureString $rootAdminPassword -AsPlainText -Force
        $rootCred            = New-Object System.Management.Automation.PSCredential (
                                  "$rootDomainName\$rootAdminUsername",
                                  $secureRootAdminPwd
                               )

        # 8. Promote to child DC
        Install-ADDSDomain -NewDomainName       $childDomainName `
                           -ParentDomainName    $rootDomainName `
                           -NewDomainNetBiosName $childDomainName `
                           -InstallDNS:$true `
                           -SafeModeAdministratorPassword $secureSafeModePwd `
                           -Credential          $rootCred `
                           -Force:$true `
                           -ErrorAction Stop
        LogErrorToFile "Successfully promoted to child DC (no reboot yet)"

        # 9. Validate resolution via hosts
        if (-not (Test-Connection -ComputerName $rootDomainName -Count 2 -Quiet)) {
            throw "Post-promotion ping of $rootDomainName failed."
        }
        LogErrorToFile "Ping to $rootDomainName succeeded"

        LogErrorToFile "Child domain creation complete"
    }
    catch {
        LogErrorToFile "Error: $_" 'ERROR'
        throw
    }
}


# Function to demote the domain controller and then remove the domain from the forest
function DemoteAndRemoveChildDomain {
    param (
        [string]$DomainControllerName,          # Root Domain admin username
        [string]$ChildDomain,          # Root Domain admin password
        [string]$localPassword,
        [string]$CredentialUser,             # Child domain name (e.g., child.example.com)
        [string]$CredentialPassword     # Local admin username for the server being demoted
   
    )
    
    try {
        Import-Module ActiveDirectory

                # Convert the password to a secure string
        $securePassword = ConvertTo-SecureString $CredentialPassword -AsPlainText -Force

        # Create the credentials
        $credentials = New-Object System.Management.Automation.PSCredential ($CredentialUser, $securePassword)

        $securelocalpassword =  ConvertTo-SecureString $localPassword -AsPlainText -Force
        
        Uninstall-ADDSDomainController -Force -LastDomainControllerInDomain -RemoveApplicationPartitions -RemoveDnsDelegation -LocalAdministratorPassword $securelocalpassword -Credential $credentials 

        # the reboot is placed at the end of all operations.
        Write-Host "All operations completed. Preparing to reboot."
            }
    catch {
        $outerror = @{ Error = $_.Exception.Message } | ConvertTo-Json -Compress
	LogErrorToFile -errorMessage $outerror
        throw $outerror
    }
}


# Function to create a new Organizational Unit
function CreateOU {
    param (
       [string]$OUName,
       [string]$Path
    )
    try {
        Import-Module ActiveDirectory
        New-ADOrganizationalUnit -Name $OUName -Path $Path
        }
     catch {
        $outerror = @{ Error = $_.Exception.Message } | ConvertTo-Json -Compress
	LogErrorToFile -errorMessage $outerror
        throw $outerror
    }
}

# Function to delete an OU
function DeleteOU {
    param (
        [string]$OUName,
        [string]$Path
    )
    try {
        Import-Module ActiveDirectory

        $ouDN = "OU=$OUName,$Path"

        Set-ADOrganizationalUnit -Identity $ouDN -ProtectedFromAccidentalDeletion $false
        Remove-ADOrganizationalUnit -Identity $ouDN -Confirm:$false -Verbose -Recursive
       
    }
     catch {
        $outerror = @{ Error = $_.Exception.Message } | ConvertTo-Json -Compress
	LogErrorToFile -errorMessage $outerror
        throw $outerror
    }
}

# Function to create a new user
function CreateUser{
  param (
        [string]$Username,
        [string]$Password,
        [string]$accessType,
        [string]$emailAddress,
        [string]$OuPath = "CN=Users,$((Get-ADDomain).DistinguishedName)"
    )
    try {
        Import-Module ActiveDirectory
        $userExists = Get-ADUser -Filter "SamAccountName -eq '$Username'" -ErrorAction SilentlyContinue
        if ($userExists) {
            throw "User $Username already exists."
        }
        $userPassword = ConvertTo-SecureString $Password -AsPlainText -Force
        
        
        $newUser = New-ADUser -SamAccountName $Username -Name $Username -AccountPassword $userPassword -Enabled $true -EmailAddress $emailAddress -Path $OuPath -PassThru
        
        
        if ($accessType -eq 'admin') {
            Add-ADGroupMember -Identity "Domain Admins" -Members $newUser.SamAccountName
        }
        $result = @{ Result = "User $Username created successfully as $accessType." } | ConvertTo-Json -Compress
        Write-Output $result
    }  catch {
        $outerror = @{ Error = $_.Exception.Message } | ConvertTo-Json -Compress
	LogErrorToFile -errorMessage $outerror
        throw $outerror
    }
}


# Function to delete a user
function DeleteUser {
    param (
        [string]$username
    )

    try {
        Import-Module ActiveDirectory
        # Check if the user exists
        $user = Get-ADUser -Filter "SamAccountName -eq '$username'" -ErrorAction Stop
        if (-not $user) {
            throw "User $username not found."
        }

        # Delete the user
        Remove-ADUser -Identity $user -Confirm:$false

        # Return success result
        $result = @{ Result = "User $username deleted successfully." } | ConvertTo-Json -Compress
        Write-Output $result
    }  catch {
        $outerror = @{ Error = $_.Exception.Message } | ConvertTo-Json -Compress
	LogErrorToFile -errorMessage $outerror
        throw $outerror
    }
}


# Function to add a new group
function AddGroup {
    param (
        [string]$groupName
    )

    try {
        Import-Module ActiveDirectory
        $groupExists = Get-ADGroup -Filter "Name -eq '$groupName'" -ErrorAction SilentlyContinue
        if ($groupExists) {
            throw "Group $groupName already exists."
        }
        New-ADGroup -Name $groupName -GroupScope Global
        $result = @{ Result = "Group $groupName created successfully." } | ConvertTo-Json -Compress
        Write-Output $result
    }  catch {
        $outerror = @{ Error = $_.Exception.Message } | ConvertTo-Json -Compress
	LogErrorToFile -errorMessage $outerror
        throw $outerror
    }
}

# Function to delete a group
function DeleteGroup {
    param (
        [string]$groupName
    )

    try {
        Import-Module ActiveDirectory
        $group = Get-ADGroup -Filter "Name -eq '$groupName'" -ErrorAction Stop
        Remove-ADGroup -Identity $group -Confirm:$false
        $result = @{ Result = "Group $groupName deleted successfully." } | ConvertTo-Json -Compress
        Write-Output $result
    }  catch {
        $outerror = @{ Error = $_.Exception.Message } | ConvertTo-Json -Compress
	LogErrorToFile -errorMessage $outerror
        throw $outerror
    }
}


# Main function to control flow based on action
function MainFunction {
    switch ($Action) { 
  
        "CreateDomainAndDC" {
            CreateDomainAndDC -rootDomainName $params[0] -childDomainName $params[1] -safeModeAdminPassword $params[2] -rootAdminUsername $params[3] -rootAdminPassword $params[4] -dnsIPAddress $params[5]
        }
        "DemoteAndRemoveChildDomain" {
            DemoteAndRemoveChildDomain -DomainControllerName $params[0] -ChildDomain $params[1] -localPassword $params[2] -CredentialUser $params[3] -CredentialPassword $params[4] 
        }
        "CreateOU" {
            CreateOU -OUName $params[0] -Path $params[1]
        }
        "DeleteOU" {
            DeleteOU -OUName $params[0] -Path $params[1]
        }
        "CreateUser" {
            if ($params[4]) {
                CreateUser -Username $params[0] -Password $params[1] -accessType $params[2] -emailAddress $params[3] -OuPath $params[4]
            } else {
                CreateUser -Username $params[0] -Password $params[1] -accessType $params[2] -emailAddress $params[3]
            }
        }
       "DeleteUser" {
            DeleteUser -username $params[0]
        }
        "AddGroup" {
            AddGroup -groupName $params[0]
        }
        "DeleteGroup" {
            DeleteGroup -groupName $params[0]
        }
        default {
            Write-Host "Error: Invalid Action"
            usage
        }
    }
}

MainFunction
