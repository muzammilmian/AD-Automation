## Overview

This repository contains a PowerShell script that automates a set of common Active Directory (AD) tasks:

- Create and promote a child domain controller (child domain of an existing root domain).
- Demote a domain controller and remove a domain from the forest.
- Create and delete Organizational Units (OUs).
- Create and delete Active Directory users.
- Create and delete Active Directory groups.

> **Warning:** Many operations are destructive (domain demotion/removal, OU deletion, user/group deletion). Run only in a test environment first and ensure you have backups (system state, AD backups).

---

## Key Features

- Creates a child domain and promotes the server to a domain controller (installs AD DS and DNS).
- Demotes a domain controller and removes the domain (with options to remove partitions / DNS delegations).
- OU, user and group management functions with basic validation and logging.
- Centralized error logging (`C:\errorLog.txt` by default).
- Minimal external dependencies (requires the `ActiveDirectory` module).

---

## Supported Platforms

- Windows Server 2016 (tested)
- Windows Server 2019 (tested)

> This script relies on Windows Server features and RSAT/ActiveDirectory PowerShell module. It should be executed on a server with the ability to install Windows features and manage AD.

---

## Prerequisites

- **Run as Administrator** — the script performs privileged operations (install Windows features, promote/demote DCs).
- **ActiveDirectory PowerShell Module** (RSAT / ADDSDeployment installed): `Import-Module ActiveDirectory`.
- Network connectivity to parent/root domain and DNS server reachable from the server where the script runs.
- Ensure you have full backups of AD and system state **before** performing destructive actions.
- PowerShell 5.1 (default on Server 2016/2019) is appropriate.

---

## Security & Safety Notes

- The script accepts plaintext passwords as parameters and uses `ConvertTo-SecureString -AsPlainText -Force`. This is for automation convenience but **not secure** for production usage. Consider using secure credential stores (e.g., Azure Key Vault, Windows Credential Manager, or querying `Get-Credential`) in production.
- Running `DemoteAndRemoveChildDomain` with incorrect parameters can permanently remove domain data. Ensure you test carefully.
- Log location: `C:\errorLog.txt`. Secure this file as it may contain error messages referencing accounts or object names.

---

## Usage

Invoke the script with `-Action` and `-params` (string array). The `-Action` parameter must be one of:

- `CreateDomainAndDC`
- `DemoteAndRemoveChildDomain`
- `CreateOU`
- `DeleteOU`
- `CreateUser`
- `DeleteUser`
- `AddGroup`
- `DeleteGroup`

### Examples

1. **Create child domain + promote to DC**
```powershell
.\ad-installation.ps1 -Action CreateDomainAndDC -params "organization.local","tech","Temp@123","Administrator","Pass@123","10.100.10.142"
```
Parameters:

- `rootDomainName` (e.g. `organization.local`)
- `childDomainName` (e.g. `tech`)
- `safeModeAdminPassword` (DSRM password for the new DC)
- `rootAdminUsername` (username in parent domain with privileges)
- `rootAdminPassword` (password for that account)
- `dnsIPAddress` (DNS resolver IP to configure on the NIC)

2. **Demote and remove child domain** 

```PowerShell
.\ad-installation.ps1 -Action DemoteAndRemoveChildDomain -params "dc01","tech.organization.local","LocalAdminPass@123","organization\Administrator","DomainAdminPass@123"
```

Parameters:

- `DomainControllerName` (server to demote)
- `ChildDomain` (FQDN)
- `localPassword` (password for local Administrator after demotion)
- `CredentialUser` (domain account with rights, `domain\user`)
- `CredentialPassword` (password for that account)

3. **Create an OU**

```PowerShell
.\ad-installation.ps1 -Action CreateOU -params "Sales","DC=fin,DC=organization,DC=local"
```

4. **Delete an OU**

``` PowerShell
.\ad-installation.ps1 -Action DeleteOU -params "Sales","DC=fin,DC=organization,DC=local"
```

5. **Create a user**
    
``` PowerShell
.\ad-installation.ps1 -Action CreateUser -params "jdoe","Temp@1234","user","jdoe@example.com","OU=Mars,DC=fin,DC=organization,DC=local"
```

6. **Delete a user**
    
``` PowerShell
.\ad-installation.ps1 -Action DeleteUser -params "jdoe"
```

7. **Create a group**
    
```PowerShell
.\ad-installation.ps1 -Action AddGroup -params "SalesTeam"
```

8. **Delete a group**

```PowerShell
.\ad-installation.ps1 -Action DeleteGroup -params "SalesTeam"
```

---

## Logging & Troubleshooting

- Errors and key info are added to `C:\errorLog.txt` with timestamps.
- If a function fails, the script logs an error and rethrows the exception.
- Common points to inspect:
    - Module availability: `Get-Module -ListAvailable ActiveDirectory`
    - Network reachability: `Test-Connection <dns-or-domain>`
    - Feature install logs: check `Event Viewer -> Application/System` for WindowsUpdate/Feature installation entries.
        
---

## Known limitations & TODO

- Passwords are passed in plaintext as parameters — consider safer secret handling.
- The script assumes NIC alias `Ethernet` by default. Provide the actual interface name if different.
- Additional validation and pre-checks may be desirable for production (e.g., netbios name length, DNS delegation checks, etc.).
- Consider adding a `-WhatIf`/`-Confirm` or `-Force` flag for dangerous operations.
    
---
## Recommended workflow for testing

1. Use an isolated lab environment (VMs) — do not run on production domain controllers.
2. Snapshot the VM(s) before running the `CreateDomainAndDC` or `DemoteAndRemoveChildDomain` functions.
3. Verify DNS connectivity and that `rootDomainName` resolves from the server before running creation.
4. Monitor the `C:\errorLog.txt` file during and after execution.
    
---
## Contribution / Changes

- Open a PR / issue for improvements (more granular validation, secure credential storage, feature flags).
