# Certificate and Refresher Tracker

A small PowerShell tool that checks a staff certificate and training register, flags anything **expired** or **expiring soon**, and writes a clear summary report. It is useful for small businesses that need to keep on top of first aid, food hygiene, forklift, gas safety, safeguarding and other refresher training.

[More of my work on rhysj.wales](https://rhysj.wales)

![Certificate expiry report showing sample data](docs/screenshot.png)

*Sample report rendered from the Markdown file included in this repository.*

It builds on the same habits used in IT and access governance work: keeping a tidy register, reviewing it regularly, and acting before something lapses.

All names, roles and providers in the sample data are fictional.

## Why it matters

The same approach applies to credentials and certificates used by IT systems: keep a register, check it regularly and deal with anything before it expires.

## What this project shows

PowerShell, CSV processing and writing reports that can run on a schedule.

## Quick start

Requires PowerShell.

```powershell
git clone https://github.com/rhysjwales/certificate-refresher-tracker.git
cd certificate-refresher-tracker
pwsh ./Check-ExpiringCertificates.ps1
```

The included sample data is fictional. No real people, companies or access records are used in the samples.

## Files

```
Check-ExpiringCertificates.ps1   The script, with comment-based help
sample-register.csv              Sample register with fictional staff and courses
sample-output/
  certificate-report.md          Sample Markdown report (checked as of 2026-12-18, 60-day window)
  certificate-report.csv         Sample CSV report with DaysRemaining and Status columns
.gitignore
```

## Register format

```csv
StaffID,Name,Role,Certificate,CompletedDate,ExpiryDate,Provider
S001,Rhian Prosser,Site Supervisor,First Aid at Work,2024-01-15,2027-01-15,Example Training Ltd
```

Dates must use the `yyyy-MM-dd` format. A blank `ExpiryDate` is reported as "No expiry", and a date that cannot be read is reported as "Invalid date". Extra columns are kept in the CSV report.

## Running it

Requires PowerShell 7 or later (`pwsh`).

```powershell
# Check sample-register.csv against today, with a 60-day warning window
pwsh ./Check-ExpiringCertificates.ps1

# Use your own register, a 90-day window and a fixed check date
pwsh ./Check-ExpiringCertificates.ps1 -InputCsv ./my-register.csv -WarningDays 90 -AsOfDate 2026-12-18 -OutputReport ./reports/q4-check

# Return exit code 2 if anything is expired, for example from a scheduled task
pwsh ./Check-ExpiringCertificates.ps1 -FailOnExpired

# Show the built-in help
Get-Help ./Check-ExpiringCertificates.ps1 -Full
```

### Parameters

| Parameter | Default | Description |
| --- | --- | --- |
| `-InputCsv` | `sample-register.csv` | Register to check |
| `-WarningDays` | `60` | Days ahead that count as "expiring soon" |
| `-AsOfDate` | today | Date to check against (`yyyy-MM-dd`) |
| `-OutputReport` | `reports/certificate-report` | Base path for the `.md` and `.csv` reports |
| `-FailOnExpired` | off | Exit with code 2 if anything is expired or has an invalid date |

The script only reads the register and never changes it.

## Status values

- **Expired:** the expiry date is before the check date.
- **Expiring soon:** the expiry date is within the warning window.
- **Valid:** the expiry date is beyond the warning window.
- **No expiry:** no expiry date is recorded.
- **Invalid date:** the expiry date could not be read.

## Sample result

Checked as of 2026-12-18 with a 60-day warning window:

```
Checked 16 records as of 2026-12-18 (warning window: 60 days).
  Expired        5
  Expiring soon  7
  Valid          3
  No expiry      1
  Invalid date   0
```

The full report is in [`sample-output/certificate-report.md`](sample-output/certificate-report.md).

## Ideas for later

- Email a weekly summary to the person responsible for training records.
- Read the register straight from an Excel workbook or a SharePoint list.
- Keep a history of reports to show that refresher checks are being carried out.
