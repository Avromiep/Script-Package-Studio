# Script-Package Studio

A modern WPF admin toolkit for Microsoft 365 and Active Directory - dark/light themes, a multi-tenant switcher, a searchable script browser, and an activity log.

## Requirements

**[Powershell 7 or higher](https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell?view=powershell-7.4)**  

**Run as administrator:** The installer version will create a shortcut which can be ran as admin. You can set it to always run as admin by going to the shortcut's properties, then "Advanced", then checking off "Run as administrator".  
For the portable version, run `Script-Package-Studio.bat` as administrator.

**Modules:** Microsoft.Graph, ExchangeOnlineManagement

On a working machine the app loads whatever Microsoft Graph and Exchange modules are already installed, exactly as before - **already-installed working versions are used as-is** (no prompt, no install). The app checks the version PowerShell would actually load (the first module folder that has it), not just the newest one installed. It only steps in when that would be broken:

- If the Microsoft Graph that PowerShell loads (the first module folder that has it) is **2.34.0 or newer** (which forces a Windows account pop-up instead of the browser), the app offers to install **Microsoft Graph 1.23.0** for browser sign-in.
- It picks an Exchange version that actually loads on your PowerShell:

  | PowerShell | Exchange it will install | Used if it's the version PowerShell loads (unless known-broken) |
  |---|---|---|
  | 7.2 / 7.3 | 3.4.0 | 3.0.0 – 3.4.0 |
  | 7.4 / 7.5 | 3.9.2 | 3.0.0 – 3.9.2 |
  | 7.6+ | 3.10.1 | 3.0.0 – 3.10.1 |

Exchange 3.7.0 and 3.7.1 are never used (they force the Windows pop-up with no way to turn it off). **Modules install only for the Windows account running the app (CurrentUser); nothing is ever removed**, and it works without an administrator.

**PowerShell support (Microsoft Learn):** 7.4 and 7.5 end **10 Nov 2026**; 7.6 (LTS) runs to **14 Nov 2028**; 7.2 and 7.3 are already out of support.

**Heads-up (March 2027):** Microsoft says Exchange module versions older than 3.10.1 may stop signing in from about **31 March 2027** (notice MC1483974). On PowerShell 7.6+ you can move to 3.10.1 from **Settings -> Microsoft modules -> Install**. On Windows Server 2012/2012 R2 (PowerShell 7.2) that isn't possible, so after that date run Script-Package Studio from Windows Server 2016+ or Windows 10/11 for Exchange tasks.

**Self-test and diagnostics:** Settings -> Microsoft modules has **Run self-test** (loads the modules in a throwaway temp folder and checks them, without signing in or touching your installed copy) and **Copy diagnostics** (a redacted report you can paste when asking for help).

**If anything breaks:** the exact version before this change is tagged **`known-good-before-pin`** on GitHub.
  
If the modules are missing, the app offers to install them the first time you sign in. You can also run the `Install-RequiredModules` script from the list to install them manually.

## The GUI

What it looks like:  
![Script-Package Studio GUI](Images/gui-v3-2.png)

A modern WPF interface with dark and light themes (toggle in the title bar; your choice is remembered).

**Tenant switcher:** Sign in to multiple Microsoft tenants and switch between them from the dropdown at the top. Saved tenants are remembered in `tenants.json` (names, accounts and tenant ids only - credentials stay in the Microsoft token caches), so switching to a known tenant usually reconnects without any prompt. Use *+ Add a tenant...* in the dropdown to sign in to another tenant, the trash button to forget one, and Connect/Disconnect to control the session without relaunching (Disconnect asks for confirmation first, so you can't drop the session by accident). See the [scripts](#scripts) section below for which scripts need a connected tenant.

**Active Directory user search:** The AD user fields on Block-User, Terminate and *Enable / Disable AD account* find the account from your domain - type a full name **or** a username and pick the person from the dropdown (it shows both and flags disabled accounts). It's a fast local lookup, so it only works when you're on a machine with the Active Directory module (e.g. a domain controller). On **Terminate** the *AD user* box is a pick-from-list picker: type a name or username, or **paste an email**, see the matching people, and pick the person - it fills in their username, and picking *is* the confirmation, so Block then runs for exactly who you chose. Pasting an email (into the *Email* box, or straight into the *AD user* box) puts the name part into the *AD user* box and opens the matching people; you still click the person, always, even when there is only one match. Changing or clearing the *Email* box means you pick the person again. Clicking Block with no one picked just opens the list and changes nothing (even if you typed an exact username). Block only asks *Email doesn't match* when the person you picked has their own, different email address (their mailbox address or an alias); it never asks because of your company's domains or whether you're signed in.

**Recipient search:** Fields that take an email address (member, mailbox, group, user...) offer type-ahead search of the connected tenant - start typing a name or address and pick the recipient from the dropdown; non-user mailboxes (shared, distribution list, Teams/M365 group, room) are tagged so you can tell them apart. On sign-in the app indexes the tenant's recipients in the background so lookups are instant; a small status light on the home screen (and mirrored onto any script window that uses the search) shows *Preparing tenant search* while it loads and *Tenant search ready* once it's done. The whole feature can be turned off under *Recipient search* in Settings.

**Script browser:** Search with `Ctrl+F`, filter by category (Microsoft 365 / Active Directory / System / App), then run a script with double-click, `Enter`, or the Run button. Each script has a small **ⓘ** button (on its tile, and in the script's window) that opens a short, plain-language explanation of what it does and how to use it - written so a non-technical person can follow it.

**Activity log:** Everything the scripts report is collected in the collapsible Activity drawer at the bottom (`Ctrl+L`), color-coded, with copy/clear buttons.

**Status bar:** Shows progress for running tasks and what ran last. The progress bar shows how far along a task is, with a moving shimmer so you can tell it's still working. While a bulk Paste List runs the main progress bar shows how much of the whole run is done, and a second bar fills up for each person as it works through the current shared mailbox, distribution list or Microsoft 365 group.

**Dialogs:** Dialogs open clear of the progress bar at the bottom of the main window; one that is too tall for the screen scrolls.

**Updating:** Updates are built into **Settings** (the gear icon) - it checks for a newer release, installs it, and offers to relaunch. (There's no separate "update" script.)

<a name="scripts"></a>

## Scripts

### Add-Contacts

*Requires sign in.* *(Shown in the list as **Add-Contacts & Guests**.)*  
Add outside people to Microsoft 365. Pick what you want to do:
- **Add contact** - creates a **mail contact** (address-book entry only; it shows in the Global Address List and can be added to distribution lists). No email is sent to the person. The name is optional - enter just the email and the address is used as the name.
- **Invite guest** - sends the person a real **B2B guest invitation email** and creates a guest account that can be given access to Teams / Microsoft 365 groups, SharePoint and apps. Skips anyone already in the directory so it never double-invites. Name optional.

Single or bulk (Open Template). The contact bulk template is a CSV (DisplayName optional + EmailAddress); the guest bulk template is a plain list of one address per line.

### Add-DistributionListMember

*Requires sign in.*  
Add a single member or multiple members to a distribution list.  
In **Paste List**, **Load people from a mailbox or group...** loads the people of a shared mailbox, distribution list or Microsoft 365 group into the box to review before you press Add All (it only reads). See [Add-MailboxMember](#add-mailboxmember).

### Add-EmailAlias

*Requires sign in.*  
Add an alias to an email.   
Also has options for adding aliases in bulk.

### Add-MailboxMember

*Requires sign in.*  
Add a member to another mailbox. It can be a shared mailbox or just another user's email.  
Also has options for adding members in bulk.  
Also has buttons for adding only SendAs, SendOnBehalf or FullAccess permissions (FullAccess is also known as ReadAndManage).  
**Load people from a mailbox or group... (in Paste List):** In Paste List, "Load people from a mailbox or group..." loads the people of a shared mailbox, distribution list or Microsoft 365 group into the paste box so you can review them first. It only reads - nothing changes until you press Add All. For a shared mailbox the dropdown picks who to load (Full Access or Send As, both, only Full Access, only Send As). Add All gives everyone Full Access, Send As and Outlook auto-mapping on a shared mailbox target, or adds them as members of a list or group. Hover the (i) icons for details. To give someone the same access as one existing person, use Copy access from a user... on the Add Mailbox Member screen instead. If you already typed a person in the Member box, Paste List starts with them in step 1. In Add mode, if step 1 still holds only that person, "Load people from a mailbox or group..." adds the loaded people to them without asking whether to replace.

**Copy a user's access:** the *Copy access from a user...* button mirrors everything one user has onto another - shared / other-mailbox access (Full Access + Send As), distribution lists, and Teams / Microsoft 365 groups (security groups optional). Enter a *From* and a *To* user, choose what to look for, and click **Preview**. It lists everything it finds as a **checklist, each item labeled with its Exchange type** (shared mailbox, user's mailbox, distribution list, Teams / Microsoft 365 group, security group). **Personal (user) mailboxes come unchecked** - so nothing personal is copied unless you deliberately tick it - while shared mailboxes, lists and groups come checked. Review, tick/untick (there are *All* / *None* shortcuts), then **Copy selected** applies only what's ticked. This matters because a mailbox is classified by its *type*, not how it's used: a personal mailbox that your org uses like a shared one still shows as a user's mailbox, so you decide. Group memberships and Send As are found instantly; Full Access on a **user** mailbox is only discovered when you tick *scan user mailboxes for Full Access* (slower - it scans every mailbox). Dynamic and on-prem-synced groups are listed as skipped since their membership can't be edited here.

### Add-TrustedSender

*Requires sign in.*  
Adds an email address or domain to the trusted senders list for all mailboxes in the current tenant. This will take a while to complete (especially in a big tenant) since all the mailboxes are having their junk email settings configured.

### Add-UnifiedGroupMember

*Requires sign in.*  
Add a single or multiple members to a Unified/Office365 Group.  
In **Paste List**, **Load people from a mailbox or group...** loads the people of a shared mailbox, distribution list or Microsoft 365 group into the box to review before you press Add All (it only reads). See [Add-MailboxMember](#add-mailboxmember).

### Add-AutoReply

*Requires sign in.*  
Turn on an automatic (out-of-office) reply for a mailbox. Write the internal and external messages, optionally schedule a start/end date, and click Confirm. The reply already set on the mailbox **loads automatically** as soon as you enter the address (an amber banner marks it as the current one) - edit it to replace it, or click **Clear preview** to start fresh. (**Show current** still reloads it manually if needed.)

### Add-AuthenticationPhoneMethod

*Requires sign in.*  
Add a phone number to a user for 2FA.  
You don't have to type the `+1 ` yourself - enter a US/Canada number as plain digits (any format, e.g. `(222) 444-6666`). For other countries, type the country code (e.g. `+44` or `00441234...`) and it's lifted out of the box up next to the flag. A country flag and the `+code` show just to the left of the box (outside it) and update live as you type, while the box keeps just the national number - so you can see which country the number is being read as. It's submitted to Microsoft in the `+CC national` format it expects.  
The 2FA methods already registered for that user **load automatically** when you enter their address (an amber banner marks them as current) - phone, alternate phone, Microsoft Authenticator, other authenticator apps, security keys, email, and so on (only the ones they actually have). **Show current** re-lists them manually, and **Remove a 2FA method** opens a picker where you select one of those methods and remove it (with a yes/no confirm) - useful when someone lost a phone or key. The banner flips to accent the moment you type a new number to add. Add a number as the primary **Mobile** or as an **Alternate mobile** (use Alternate when a mobile is already set).  
Also has options for bulk (the same number formatting applies to the CSV).

### Block-User

*Requires sign in. The **Block AD** step needs the Active Directory module (a domain controller, or a PC with the RSAT AD tools) - but you can block **email only** without it; it just won't do the AD part.*  
For AD: This will disable the AD account of the entered user.  
For O365: This will disable the account, convert the mailbox to type shared,  change the password to something random, remove all licenses and remove any 2FA number associated with the account. Has options for adding members to the shared mailbox and for adding an auto-reply.  
Bulk options will be added in the future.

### Terminate-Disable-ADAndEmailAccounts

*Requires sign in. The **Block AD** step needs the Active Directory module (a domain controller, or a PC with the RSAT AD tools) - but you can disable **email only** without it; it just won't do the AD part.*  
Full offboarding for someone who has left: disables their Active Directory and Microsoft 365 accounts, converts the mailbox to shared, removes licenses and 2FA, revokes their sessions, and can set an auto-reply and give a manager access to the mailbox. Also has a bulk (CSV) option.  
**Blocking sign-in comes first.** On the email side the password reset, session sign-out and cloud-account disable all run **before** the mailbox is converted to shared - so if the mailbox conversion fails (or there is no mailbox), the person is still locked out, and the error is reported. The license is removed only **after** the mailbox is safely shared (or when there is no mailbox), so no mail is ever lost.  
For the AD account, pick the person from the *AD user* list (type a name or username, or paste an email - see [Active Directory user search](#the-gui) above). Pasting an email into the *Email* box (or the *AD user* box) puts the name part into the *AD user* box and opens the list; you always click the person, even when there is only one match, and changing or clearing the *Email* box means you pick again. Picking is the confirmation, so you always disable exactly who you chose; Block with no one picked just opens the list. Block only asks *Email doesn't match* when the picked account has its own, different email address.  
Everyone you block here is quietly added to the encrypted [Recently terminated users](#recent-terminations) list so you can look them up and copy their details later.

### Set-UserAccountState

*The AD module is needed (a domain controller, or a PC with the RSAT AD tools). No sign-in required.*  
Enable or disable one Active Directory account - the **Account is disabled** tick on a user's profile that blocks them from signing in. Find the person the same way as on Terminate (type a name or username and pick from the dropdown); the status shows whether the account is **Disabled** and whether it's **Locked out**. **Disable** blocks sign-in; **Enable & unlock** turns the account back on *and* clears any lockout. Picking from the list is the confirmation, and the account is re-checked the instant before it changes.

### Recent-Terminations

*No sign-in required. Local to this PC.*  
A look back at the people you've recently terminated, so you can copy a username or email without digging through anything. Everyone you block on **Terminate** is added here automatically - there's nothing to switch on.  
The list is **encrypted and kept on this computer only** (it never leaves the machine) and holds the most recent 50. The first time you open it you set a password; after that you type that password to open it (recording new terminations never asks for a password, so offboarding is never interrupted). Each person is a card with when they were terminated, their username and their email, each with a copy icon; a trash icon removes just that card. **Reset list** wipes the whole list and its password - use it if you forget the password (it can't be undone).

### Clear-RecycleBin

Empties all recycle bins on the computer. For a terminal server, this would mean deleting the contents of everyone's recycle bins.

### Convert-UnifiedGroupToDistributionGroup

*Requires sign in.*  
Creates a new distribution list using the members of an existing Microsoft 365 (Unified) group.  
Has an input field for an email address of a Microsoft 365 Group. The script will create a new distribution list, get all the members of the M365 group and then add them to the newly created distribution list. The name of the new distribution list will be the first part of the email entered with "-New" tacked on.  
Also includes a tab for converting M365 groups in bulk.   
If you want to change the names/addresses of the newly created distribution list(s) or if you want to delete the old M365 group(s) you will need to do it manually from the Office365 admin web portal.

### Enable-Archive

*Requires sign in.*  
Turn on archiving, jumpstart archiving or turn on auto-expanding archive for a mailbox.  

### Get-UserMemberships

*Requires sign in. (Shown in the list as **Get-UserMemberships (group & access report)**.)*  
A read-only report of what a person belongs to and can act as. Enter one email (type-ahead search) and click **Look up**, or **Paste list** to do several people at once. Each person gets their own block with the **name and email on every row**, laid out in columns by type - **Shared mailboxes**, **Security groups**, **Distribution lists**, **Teams / Microsoft 365 groups**, **User mailboxes** - each with a count and scrollable just like the email search. The mailbox columns are the mailboxes the person can **Send As**. **Copy** (at the bottom) puts a tidy plain-text list, grouped by person, on the clipboard - ready to paste into an email answering "what groups is this person in?".  
It's built to stay fast: it reads cloud groups (one lookup) and Send As only - there's **no** slow full-mailbox Full Access scan. It lists groups that **have an email address**, so mail-enabled security groups show up but pure (no-address) security groups don't; dynamic and on-prem-synced groups are listed too, tagged. A mistyped address is called out ("couldn't look this up") rather than shown as an empty person.

### Install-RequiredModules

Installs required modules for the script package to work.  
Installs the Microsoft Graph and Exchange modules this app needs, picking versions that keep browser sign-in and that load on your PowerShell (see the Modules note under Requirements). Already-installed working versions are used as-is; installs are per-user and nothing is removed.

### New-ADAccounts

*Requires run on server with Active Directory.*  
Add Active Directory accounts in bulk.  
The script will auto-detect the ActiveDirectory domain/forest name, but it can be changed if necessary.

### New-ADAndEmailAccounts

*Requires sign in. Requires run on server with Active Directory.*  
The script will auto-detect the ActiveDirectory domain/forest name, but it can be changed if necessary.  
The email domain to use for the new email accounts must be entered or the email accounts won't be created.  
Choose a license for the new email account from the list and make sure to purchase enough licenses before running the script or none will be assigned.  

### New-EmailAccounts
*Requires sign in.*  
Use the button to open and fill out the template.  
Choose a license for the new email account from the list and make sure to purchase enough licenses before running the script or none will be assigned.  

### Remove-DistributionListMember

*Requires sign in.*  
Remove a single member or multiple members from a distribution list.

### Remove-MailboxMember

*Requires sign in.*  
Remove a member from another mailbox. It can be a shared mailbox or just another user's email.  
Also has options for removing members in bulk.  
Also has buttons for removing only SendAs, SendOnBehalf or FullAccess permissions (FullAccess is also known as ReadAndManage).

### Remove-UnifiedGroupMember

*Requires sign in.*  
Removes a single or multiple members from a Unified/Office365 group.

### Remove-EmailAlias

*Requires sign in.*  
Remove an alias from a mailbox (the primary address stays). Also has options for removing aliases in bulk, and for removing numbered/incremental aliases.

### Remove-UserFromAllGroups

*Requires sign in.*  
Remove a user from all (or the ones you choose) of the tenant's groups - distribution lists, Teams / Microsoft 365 groups, and security groups. Useful when offboarding someone.

### Reset-MFA

*Requires sign in.*  
Clear a user's 2FA (MFA) methods so they re-register from scratch - for example after they lost their phone. Single or bulk.

### Set-License

*Requires sign in.*  
Assign, remove, or swap Microsoft 365 licenses for a user. Single or bulk.

### Set-ACLPermissions

A tool for dealing with ACL permissions.  
Has bulk options.

### Set-NTP

A tool for checking the time server and configuration of the current computer/server. Can set it to time.windows.com.

### Show-Information

Script-Package Studio info and links.

## Logging

Most of the scripts write a transcript in the `Logs` folder - one file per script (e.g. `Logs\Terminate-Disable-ADAndEmailAccounts.txt`). Each run **appends** to that script's own file (older runs are kept, not overwritten), under a header showing when it ran, the Windows user who ran it on this machine, and the tenant. A combined `Logs\_All.log` collects **every** run across all scripts, so the on-screen **Logs** panel can show the whole history, not just the current session.  
Email addresses are masked in `_All.log`, and the usual rule still holds everywhere else: the logs carry usernames, machine names and counts, never the addresses of the people you manage. Each file is capped and trims its oldest entries once it gets large. (The one place terminated people's details are kept is the separate, encrypted [Recently terminated users](#recent-terminations) list - never the logs.)

## Credits

Icons: [Fluent System Icons](https://github.com/microsoft/fluentui-system-icons) by Microsoft (MIT). The font is bundled in `Fonts/` so icons render on every Windows version - see `Fonts/FluentSystemIcons-LICENSE.txt`.
