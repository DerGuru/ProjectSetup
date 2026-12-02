<#
.SYNOPSIS
  Step 1 of the availability report: reads the invitees and the free/busy data of a meeting series from the classic Outlook.

.DESCRIPTION
  Uses the classic Outlook (COM) with the account of Configuration.md (section 9); Outlook is started in the background if it is not running.
  Nothing is changed in the mailbox and no mail content is read: only the series (subject, time, invitees) and the free/busy status of the invitees.
  Writes <run folder>\input\availability.json:
    invitees[].awayDays   workdays with at least one "Away" slot (minutes, kind full|partial)
    meetings[]            occurrences of the series in the period with the invitees who are "Away" at the meeting time

.PARAMETER Months
  Length of the period starting at -From. Default: AvailabilityMonths of Configuration.md.

.PARAMETER From
  First day of the period (yyyy-MM-dd). Default: today.

.PARAMETER Series
  Start of the subject of the meeting series. Default: AvailabilitySeries of Configuration.md.

.PARAMETER Account
  Email address of the Outlook account. Default: AvailabilityAccount of Configuration.md.

.PARAMETER ExcludeOrganizer
  By default the owner of the account (the organizer, who is not in the invitee list) is added with the own free/busy status.

.EXAMPLE
  .\1-Collect.ps1
  .\1-Collect.ps1 -Months 2 -From 2027-01-01
#>
param(
  [string]$RunDir = '',
  [int]$Months = 0,
  [string]$From = '',
  [string]$Series = '',
  [string]$Account = '',
  [switch]$ExcludeOrganizer
)
. "$PSScriptRoot\Availability.Common.ps1"
if (-not $Series) { $Series = $script:Cfg.Series }
if (-not $Account) { $Account = $script:Cfg.Account }
if ($Months -le 0) { $Months = $script:Cfg.Months }
$RunDir = New-RunDir $RunDir
$ci = $script:Ci
$rangeStart = if ($From) { (ConvertFrom-IsoDate $From) } else { (Get-Date).Date }
$rangeEnd = $rangeStart.AddMonths($Months)   # exclusive

Write-Host "== Outlook ($Account)"
$ol = New-Object -ComObject Outlook.Application
$ns = $ol.GetNamespace('MAPI')
$acct = $null
foreach ($a in $ns.Accounts) { if ($a.SmtpAddress -eq $Account) { $acct = $a } }
if (-not $acct) { throw "Account $Account not found in the Outlook profile (found: $(($ns.Accounts | ForEach-Object { $_.SmtpAddress }) -join ', '))." }
$cal = $acct.DeliveryStore.GetDefaultFolder(9)

$seriesFilter = $Series.Replace("'", "''")
$masters = @($cal.Items.Restrict("@SQL=""urn:schemas:httpmail:subject"" LIKE '$seriesFilter%'") | Where-Object { $_.RecurrenceState -eq 1 })
if (-not $masters.Count) { throw "No recurring meeting series starting with '$Series' found in the calendar of $Account." }
if ($masters.Count -gt 1) { throw "Series is ambiguous ($($masters.Count) matches: $(($masters | ForEach-Object { $_.Subject }) -join '; ')). Use a longer series name (AvailabilitySeries in Configuration.md or -Series)." }
$master = $masters[0]
$pattern = $master.GetRecurrencePattern()
Write-Host "   Series: $($master.Subject) ($($master.Recipients.Count) invitees)"

$items = $cal.Items
$items.IncludeRecurrences = $true
$items.Sort('[Start]')
$cul = [Globalization.CultureInfo]::CurrentCulture
$restrict = "[Start] >= '$($rangeStart.ToString('g', $cul))' AND [Start] < '$($rangeEnd.ToString('g', $cul))'"
$occurrences = @($items.Restrict($restrict) | Where-Object { $_.Subject.StartsWith($Series, [StringComparison]::OrdinalIgnoreCase) } | ForEach-Object { [pscustomobject]@{ Start = $_.Start; End = $_.End } })
if (-not $occurrences.Count) { throw "No occurrences of the series between $($rangeStart.ToString('yyyy-MM-dd')) and $($rangeEnd.ToString('yyyy-MM-dd'))." }
Write-Host "   Occurrences in the period: $($occurrences.Count)"

Write-Host '== Free/busy'
$holidays = @(Get-PublicHolidays $rangeStart $rangeEnd)
$people = @($master.Recipients | ForEach-Object { $_ })
if (-not $ExcludeOrganizer -and $acct.CurrentUser.Name -notin @($people | ForEach-Object { $_.Name })) { $people = @($acct.CurrentUser) + $people }
$invitees = @()
$slotsByName = @{}
foreach ($r in $people) {
  $slots = @{}; $err = $null
  try {
    $cursor = $rangeStart
    while ($cursor -lt $rangeEnd) {
      # 30 minutes per character; 3 = out of office. The last day of the returned string is incomplete (only zeros), so it is dropped and read again by the next chunk
      $fb = $r.FreeBusy($cursor, 30, $true)
      $days = [math]::Floor($fb.Length / 48) - 1
      if ($days -lt 1) { throw "Free/busy string too short at $($cursor.ToString('yyyy-MM-dd'))" }
      for ($k = 0; $k -lt $days * 48; $k++) {
        $t = $cursor.AddMinutes(30 * $k); if ($t -ge $rangeEnd) { break }
        $slots[$t] = [string]$fb[$k]
      }
      $cursor = $cursor.AddDays($days)
    }
  }
  catch { $err = $_.Exception.Message }

  $awayDays = @()
  if (-not $err) {
    for ($d = $rangeStart; $d -lt $rangeEnd; $d = $d.AddDays(1)) {
      if (-not (Test-Workday $d)) { continue }
      $min = 0
      for ($k = 12; $k -lt 48; $k++) { if ($slots[$d.AddMinutes(30 * $k)] -eq '3') { $min += 30 } }
      if ($min -gt 0) { $awayDays += [ordered]@{ date = $d.ToString('yyyy-MM-dd'); awayMinutes = $min; kind = $(if ($min -ge $script:FullDayMinutes) { 'full' } else { 'partial' }); source = 'outlook'; holiday = $null } }
    }
  }
  # Holidays of the home region count as full-day absences
  $region = Get-PersonRegion $r.Name
  if (-not $err) {
    $byDate = @{}
    foreach ($a in $awayDays) { $byDate[$a.date] = $a }
    foreach ($h in @($holidays | Where-Object { $_.region -eq $region })) {
      $base = $byDate[$h.date]
      $byDate[$h.date] = [ordered]@{ date = $h.date; awayMinutes = $(if ($base) { $base.awayMinutes } else { 0 }); kind = 'full'; source = $(if ($base) { 'outlook+holiday' } else { 'holiday' }); holiday = $h.name }
    }
    $awayDays = @($byDate.Values | Sort-Object { $_.date })
  }
  $invitees += [ordered]@{ name = $r.Name; region = $region; awayDays = $awayDays; error = $err }
  $slotsByName[$r.Name] = $slots
  Write-Host ("   {0,-34} {1,-6} full days: {2,2}  partial: {3,2}{4}" -f $r.Name, $region, @($awayDays | Where-Object kind -eq 'full').Count, @($awayDays | Where-Object kind -eq 'partial').Count, $(if ($err) { "  ERROR: $err" }))
}
# The holiday table only lists regions to which at least one person with data belongs
$usedRegions = @($invitees | Where-Object { -not $_.error } | ForEach-Object { $_.region })
$holidays = @($holidays | Where-Object { $_.region -in $usedRegions })

$meetings = @()
foreach ($o in $occurrences) {
  $away = @()
  $meetingDate = $o.Start.ToString('yyyy-MM-dd')
  foreach ($r in $invitees) {
    if ($r.error) { continue }
    $hit = $false
    for ($t = $o.Start; $t -lt $o.End; $t = $t.AddMinutes(30)) {
      $slot = $t.Date.AddMinutes(30 * [math]::Floor($t.TimeOfDay.TotalMinutes / 30))
      if ($slotsByName[$r.name][$slot] -eq '3') { $away += $r.name; $hit = $true; break }
    }
    if (-not $hit -and @($r.awayDays | Where-Object { $_.date -eq $meetingDate -and $_.source -eq 'holiday' }).Count) { $away += ('{0} (holiday)' -f $r.name) }
  }
  $meetings += [ordered]@{ date = $meetingDate; start = $o.Start.ToString('HH:mm'); end = $o.End.ToString('HH:mm'); awayNames = $away }
}

$data = [ordered]@{
  collectedAt = (Get-Date).ToString('s')
  timeZone    = (Get-TimeZone).Id
  account     = $Account
  rangeStart  = $rangeStart.ToString('yyyy-MM-dd')
  rangeEnd    = $rangeEnd.ToString('yyyy-MM-dd')
  series      = [ordered]@{
    subject  = $master.Subject
    schedule = ('weekly, {0}s {1}-{2}' -f $occurrences[0].Start.DayOfWeek, $pattern.StartTime.ToString('HH:mm'), $pattern.EndTime.ToString('HH:mm'))
  }
  invitees    = $invitees
  holidays    = $holidays
  meetings    = $meetings
}
$inputDir = Join-Path $RunDir 'input'
New-Item -ItemType Directory -Force $inputDir | Out-Null
$file = Join-Path $inputDir 'availability.json'
[IO.File]::WriteAllText($file, ($data | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
Write-Host "Run folder: $RunDir"
Write-Host "Data written: $file"
