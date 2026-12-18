<#
.SYNOPSIS
    Checks a certificate and training register for expired items and items due to expire soon.

.DESCRIPTION
    Reads a CSV register of staff certificates, licences and refresher training, works out
    the status of each record against a chosen date, and writes a summary report.

    Status values:
      Expired        The expiry date is before the check date.
      Expiring soon  The expiry date is within the warning window (default 60 days).
      Valid          The expiry date is beyond the warning window.
      No expiry      The expiry date is blank.
      Invalid date   The expiry date could not be read.

    Dates in the CSV must use the ISO format yyyy-MM-dd.

.PARAMETER InputCsv
    Path to the register CSV. Expected columns:
    StaffID, Name, Role, Certificate, CompletedDate, ExpiryDate, Provider.
    Extra columns are kept in the CSV report.

.PARAMETER WarningDays
    How many days ahead counts as "expiring soon". Default is 60.

.PARAMETER AsOfDate
    The date to check against, in yyyy-MM-dd format. Defaults to today.

.PARAMETER OutputReport
    Base path for the reports, without an extension. The script writes
    <OutputReport>.md and <OutputReport>.csv. Default is ./reports/certificate-report.

.PARAMETER FailOnExpired
    Return exit code 2 if any record is expired or has an invalid date.
    Useful when running the script as a scheduled check.

.EXAMPLE
    ./Check-ExpiringCertificates.ps1

    Checks sample-register.csv against today's date with a 60-day warning window.

.EXAMPLE
    ./Check-ExpiringCertificates.ps1 -InputCsv ./sample-register.csv -WarningDays 90 -AsOfDate 2026-12-18 -OutputReport ./reports/q4-check

    Checks with a 90-day window against a fixed date and writes reports/q4-check.md and .csv.

.NOTES
    Requires PowerShell 7 or later. Read-only: the input CSV is never modified.
#>
[CmdletBinding()]
param(
    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$InputCsv = (Join-Path $PSScriptRoot 'sample-register.csv'),

    [Parameter()]
    [ValidateRange(0, 3650)]
    [int]$WarningDays = 60,

    [Parameter()]
    [ValidatePattern('^\d{4}-\d{2}-\d{2}$')]
    [string]$AsOfDate,

    [Parameter()]
    [ValidateNotNullOrEmpty()]
    [string]$OutputReport = (Join-Path $PSScriptRoot 'reports/certificate-report'),

    [Parameter()]
    [switch]$FailOnExpired
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$invariant = [System.Globalization.CultureInfo]::InvariantCulture

function ConvertTo-IsoDate {
    param([string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return $null }
    $parsed = [datetime]::MinValue
    $ok = [datetime]::TryParseExact($Value.Trim(), 'yyyy-MM-dd', $invariant,
        [System.Globalization.DateTimeStyles]::None, [ref]$parsed)
    if ($ok) { return $parsed.Date }
    return $null
}

function Get-MarkdownCell {
    param([object]$Value)
    if ($null -eq $Value) { return '' }
    return ([string]$Value).Replace('|', '\|')
}

# ---------- Work out the check date ----------

if ($AsOfDate) {
    $checkDate = ConvertTo-IsoDate $AsOfDate
    if (-not $checkDate) { throw "AsOfDate '$AsOfDate' is not a valid yyyy-MM-dd date." }
}
else {
    $checkDate = (Get-Date).Date
}

# ---------- Read the register ----------

if (-not (Test-Path -LiteralPath $InputCsv -PathType Leaf)) {
    throw "Input CSV not found: $InputCsv"
}

$records = @(Import-Csv -LiteralPath $InputCsv)
if ($records.Count -eq 0) {
    Write-Warning "The register '$InputCsv' has no rows."
}

$requiredColumns = 'StaffID', 'Name', 'Certificate', 'ExpiryDate'
if ($records.Count -gt 0) {
    $columns = $records[0].PSObject.Properties.Name
    $missing = $requiredColumns | Where-Object { $_ -notin $columns }
    if ($missing) { throw "Input CSV is missing required column(s): $($missing -join ', ')" }
}

# ---------- Work out the status of each record ----------

$results = foreach ($record in $records) {
    $rawExpiry = [string]$record.ExpiryDate
    $expiry = ConvertTo-IsoDate $rawExpiry
    $daysLeft = $null

    if ([string]::IsNullOrWhiteSpace($rawExpiry)) {
        $status = 'No expiry'
    }
    elseif (-not $expiry) {
        $status = 'Invalid date'
    }
    else {
        $daysLeft = ($expiry - $checkDate).Days
        if ($daysLeft -lt 0) { $status = 'Expired' }
        elseif ($daysLeft -le $WarningDays) { $status = 'Expiring soon' }
        else { $status = 'Valid' }
    }

    $row = [ordered]@{}
    foreach ($property in $record.PSObject.Properties) { $row[$property.Name] = $property.Value }
    $row['DaysRemaining'] = $daysLeft
    $row['Status'] = $status
    [pscustomobject]$row
}

$statusOrder = @{ 'Expired' = 0; 'Invalid date' = 1; 'Expiring soon' = 2; 'Valid' = 3; 'No expiry' = 4 }
$results = @($results | Sort-Object @{ Expression = { $statusOrder[$_.Status] } },
                                     @{ Expression = { if ($null -eq $_.DaysRemaining) { [int]::MaxValue } else { $_.DaysRemaining } } },
                                     Name)

# ---------- Summarise ----------

$counts = [ordered]@{}
foreach ($status in 'Expired', 'Expiring soon', 'Valid', 'No expiry', 'Invalid date') {
    $counts[$status] = @($results | Where-Object Status -eq $status).Count
}

$needsAction = @($results | Where-Object { $_.Status -in 'Expired', 'Expiring soon', 'Invalid date' })

# ---------- Write the reports ----------

$reportDirectory = Split-Path -Path $OutputReport -Parent
if ($reportDirectory -and -not (Test-Path -LiteralPath $reportDirectory)) {
    New-Item -ItemType Directory -Path $reportDirectory | Out-Null
}
$csvPath = "$OutputReport.csv"
$mdPath = "$OutputReport.md"

$results | Export-Csv -LiteralPath $csvPath -Encoding utf8

$md = [System.Collections.Generic.List[string]]::new()
$md.Add('# Certificate and refresher expiry report')
$md.Add('')
$md.Add("- Check date: $($checkDate.ToString('yyyy-MM-dd', $invariant))")
$md.Add("- Warning window: $WarningDays days")
$md.Add("- Register: $(Split-Path -Path $InputCsv -Leaf)")
$md.Add("- Records checked: $($results.Count)")
$md.Add('')
$md.Add('## Summary')
$md.Add('')
$md.Add('| Status | Records |')
$md.Add('| --- | ---: |')
foreach ($status in $counts.Keys) { $md.Add("| $status | $($counts[$status]) |") }
$md.Add('')
$md.Add('## Action needed')
$md.Add('')
if ($needsAction.Count -eq 0) {
    $md.Add('Nothing is expired or due to expire within the warning window.')
}
else {
    $md.Add('| Staff ID | Name | Certificate | Expiry date | Days remaining | Status |')
    $md.Add('| --- | --- | --- | --- | ---: | --- |')
    foreach ($r in $needsAction) {
        $md.Add("| $(Get-MarkdownCell $r.StaffID) | $(Get-MarkdownCell $r.Name) | $(Get-MarkdownCell $r.Certificate) | $(Get-MarkdownCell $r.ExpiryDate) | $(Get-MarkdownCell $r.DaysRemaining) | $($r.Status) |")
    }
}
$md.Add('')
$md.Add('## Full register')
$md.Add('')
$md.Add('| Staff ID | Name | Role | Certificate | Expiry date | Days remaining | Status |')
$md.Add('| --- | --- | --- | --- | --- | ---: | --- |')
foreach ($r in $results) {
    $role = if ($r.PSObject.Properties.Name -contains 'Role') { $r.Role } else { '' }
    $md.Add("| $(Get-MarkdownCell $r.StaffID) | $(Get-MarkdownCell $r.Name) | $(Get-MarkdownCell $role) | $(Get-MarkdownCell $r.Certificate) | $(Get-MarkdownCell $r.ExpiryDate) | $(Get-MarkdownCell $r.DaysRemaining) | $($r.Status) |")
}
$md.Add('')
$md.Add('_Generated by Check-ExpiringCertificates.ps1. Check the register before booking or chasing any refreshers._')

Set-Content -LiteralPath $mdPath -Value $md -Encoding utf8

# ---------- Show the result ----------

Write-Host "Checked $($results.Count) records as of $($checkDate.ToString('yyyy-MM-dd', $invariant)) (warning window: $WarningDays days)."
foreach ($status in $counts.Keys) {
    Write-Host ("  {0,-14} {1}" -f $status, $counts[$status])
}
if ($needsAction.Count -gt 0) {
    Write-Host ''
    foreach ($r in $needsAction) {
        Write-Host ("  {0,-14} {1,-9} {2,-16} {3,-30} {4,10}  {5}" -f $r.Status, $r.StaffID, $r.Name, $r.Certificate, $r.ExpiryDate, $r.DaysRemaining)
    }
}
Write-Host "Reports written:"
Write-Host "  $mdPath"
Write-Host "  $csvPath"

if ($FailOnExpired -and ($counts['Expired'] -gt 0 -or $counts['Invalid date'] -gt 0)) {
    exit 2
}
