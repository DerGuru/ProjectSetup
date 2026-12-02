# Shared helpers of the availability report scripts. Not started directly: every script dot-sources it
#   . "$PSScriptRoot\Availability.Common.ps1"
# All project values come from Configuration.md, section 9 (via ..\scripts\ProjectConfig.ps1).
# Run folder layout (runs\<date>\): input\availability.json, output\Availability.md, summary.json

$ErrorActionPreference = 'Stop'
$OutputEncoding = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)

. (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts\ProjectConfig.ps1')

$script:AvRoot = $PSScriptRoot
$script:Ci = [Globalization.CultureInfo]::InvariantCulture
$script:Project = Get-ValidProjectConfig
if (-not $script:Project.availability.enabled) { throw 'AvailabilityEnabled is No in Configuration.md: the availability report is not enabled. Set it to Yes in section 9 of Configuration.md and run Install.ps1.' }
$script:Cfg = @{
  Organization = $script:Project.devops.organization
  Project      = $script:Project.devops.project
  WikiName     = $script:Project.devops.wikiName
  TenantId     = $script:Project.devops.tenantId
  Account      = $script:Project.availability.account
  Series       = $script:Project.availability.series
  PagePath     = $script:Project.availability.wikiPage
  Months       = [int]$script:Project.availability.months
}
$script:ApiBase = "https://dev.azure.com/$($script:Cfg.Organization)/$([uri]::EscapeDataString($script:Cfg.Project))"
# A day counts as a full-day absence with at least this many minutes of "Away" between 06:00 and 24:00 local time
$script:FullDayMinutes = 480
$script:PageHeadings = '# Availability', '## Absences per week', '## Public holidays'

# ---------- Run folder ----------
function New-RunDir([string]$RunDir) {
  if (-not $RunDir) { $RunDir = Join-Path $script:AvRoot ('runs\' + (Get-Date).ToString('yyyy-MM-dd')) }
  New-Item -ItemType Directory -Force $RunDir | Out-Null
  (Resolve-Path $RunDir).Path
}
function Resolve-RunDir([string]$RunDir) {
  if ($RunDir) { if (-not (Test-Path $RunDir)) { throw "Run folder not found: $RunDir" }; return (Resolve-Path $RunDir).Path }
  $latest = Get-ChildItem (Join-Path $script:AvRoot 'runs') -Directory -ErrorAction SilentlyContinue |
    Where-Object { Test-Path (Join-Path $_.FullName 'input\availability.json') } | Sort-Object Name -Descending | Select-Object -First 1
  if (-not $latest) { throw 'No run found. Run 1-Collect.ps1 first.' }
  $latest.FullName
}

# ---------- Azure DevOps ----------
function Get-AdoToken {
  $t = az account get-access-token --tenant $script:Cfg.TenantId --resource 499b84ac-1321-427f-aa17-267ca6975798 --query accessToken -o tsv 2>$null
  if (-not $t) { throw "No Azure DevOps token. Run: az login --tenant $($script:Cfg.TenantId)" }
  $t
}
function Publish-WikiPage([string]$path, [string]$content) {
  $headers = @{ Authorization = "Bearer $(Get-AdoToken)" }
  $base = "$($script:ApiBase)/_apis/wiki/wikis/$([uri]::EscapeDataString($script:Cfg.WikiName))/pages"
  $url = "${base}?path=$([uri]::EscapeDataString($path))&api-version=7.1"
  $etag = $null
  try { $r = Invoke-WebRequest -Uri $url -Headers $headers; $etag = $r.Headers['ETag'] | Select-Object -First 1 }
  catch { if ([int]$_.Exception.Response.StatusCode -ne 404) { throw } }
  $h = $headers.Clone(); if ($etag) { $h['If-Match'] = $etag }
  $null = Invoke-RestMethod -Uri $url -Headers $h -Method Put -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes((@{ content = $content } | ConvertTo-Json)))
  Write-Host "   $path ($(if ($etag) { 'updated' } else { 'created' }))"
}
function Get-WikiPageUrl([string]$path) {
  "$($script:ApiBase)/_wiki/wikis/$([uri]::EscapeDataString($script:Cfg.WikiName))?pagePath=$([uri]::EscapeDataString($path))"
}

# ---------- Dates and absent days ----------
function ConvertFrom-IsoDate([string]$s) { [datetime]::ParseExact($s, 'yyyy-MM-dd', $script:Ci) }
function Test-Workday([datetime]$d) { $d.DayOfWeek -ne [DayOfWeek]::Saturday -and $d.DayOfWeek -ne [DayOfWeek]::Sunday }

# Workdays (yyyy-MM-dd) with a full-day absence of one invitee: Outlook "Away" or public holiday of the home region
function Get-AbsentWorkdays($invitee) {
  @($invitee.awayDays | Where-Object { $_.kind -eq 'full' -and $_.source -ne 'weekend' } | ForEach-Object { $_.date })
}
# Mondays of the calendar weeks that overlap the period
function Get-WeekStarts([datetime]$first, [datetime]$last) {
  $monday = $first.AddDays(-(([int]$first.DayOfWeek + 6) % 7))
  $weeks = @()
  while ($monday -le $last) { $weeks += $monday; $monday = $monday.AddDays(7) }
  $weeks
}
# Five characters Monday to Friday: absent, present, outside the period
function Format-WeekCell($absent, [datetime]$monday, [datetime]$first, [datetime]$last) {
  $chars = foreach ($i in 0..4) {
    $d = $monday.AddDays($i)
    if ($d -lt $first -or $d -gt $last) { '·' } elseif ($absent -contains $d.ToString('yyyy-MM-dd')) { '■' } else { '□' }
  }
  -join $chars
}

# ---------- Public holidays ----------
# DE-RP: Rheinland-Pfalz, DE-BB: Brandenburg (nationwide holidays plus the state holidays; checked against feiertage-api.de for 2027).
# US-NJ: holidays of the State of New Jersey agencies (nj.gov/nj/about/facts/holidays.shtml), on the observed weekday.
# NONE: no public holidays.
$script:RegionNames = [ordered]@{ 'DE-RP' = 'Rheinland-Pfalz'; 'DE-BB' = 'Brandenburg'; 'US-NJ' = 'New Jersey state agency holidays (on the observed weekday)' }
# Home region of each person (display name in Outlook, case-insensitive): the holidays of that region count as full-day absences.
# Everybody else gets the default region (section 9 of Configuration.md).
$script:PersonRegions = @{}
foreach ($p in @($script:Project.availability.personRegions)) { $script:PersonRegions[[string]$p.name] = [string]$p.region }
$script:DefaultRegion = [string]$script:Project.availability.defaultRegion
# Regions for which holidays are calculated (NONE has none)
$script:HolidayRegions = @((@($script:PersonRegions.Values) + $script:DefaultRegion) | Where-Object { $script:RegionNames.Contains($_) } | Sort-Object -Unique)
function Get-PersonRegion([string]$name) { if ($script:PersonRegions.ContainsKey($name)) { $script:PersonRegions[$name] } else { $script:DefaultRegion } }
function Get-EasterSunday([int]$y) {
  $a = $y % 19; $b = [math]::Floor($y / 100); $c = $y % 100; $d = [math]::Floor($b / 4); $e = $b % 4
  $f = [math]::Floor(($b + 8) / 25); $g = [math]::Floor(($b - $f + 1) / 3); $h = (19 * $a + $b - $d - $g + 15) % 30
  $i = [math]::Floor($c / 4); $k = $c % 4; $l = (32 + 2 * $e + 2 * $i - $h - $k) % 7; $m = [math]::Floor(($a + 11 * $h + 22 * $l) / 451)
  $month = [math]::Floor(($h + $l - 7 * $m + 114) / 31); $day = (($h + $l - 7 * $m + 114) % 31) + 1
  [datetime]::new($y, $month, $day)
}
function Get-NthWeekday([int]$y, [int]$month, [DayOfWeek]$dow, [int]$n) {
  $d = [datetime]::new($y, $month, 1)
  while ($d.DayOfWeek -ne $dow) { $d = $d.AddDays(1) }
  $d.AddDays(7 * ($n - 1))
}
function Get-LastWeekday([int]$y, [int]$month, [DayOfWeek]$dow) {
  $d = [datetime]::new($y, $month, 1).AddMonths(1).AddDays(-1)
  while ($d.DayOfWeek -ne $dow) { $d = $d.AddDays(-1) }
  $d
}
function Get-UsObserved([datetime]$d) {
  if ($d.DayOfWeek -eq [DayOfWeek]::Saturday) { $d.AddDays(-1) } elseif ($d.DayOfWeek -eq [DayOfWeek]::Sunday) { $d.AddDays(1) } else { $d }
}
# Holidays on workdays in [from, to) of the configured regions as objects with date (yyyy-MM-dd), region, name
function Get-PublicHolidays([datetime]$from, [datetime]$to) {
  $list = @()
  foreach ($y in $from.Year..($to.Year + 1)) {
    $easter = Get-EasterSunday $y
    $de = @(
      @('New Year', [datetime]::new($y, 1, 1)), @('Good Friday', $easter.AddDays(-2)), @('Easter Monday', $easter.AddDays(1)),
      @('May Day', [datetime]::new($y, 5, 1)), @('Ascension Day', $easter.AddDays(39)), @('Whit Monday', $easter.AddDays(50)),
      @('German Unity Day', [datetime]::new($y, 10, 3)), @('Christmas Day', [datetime]::new($y, 12, 25)), @('Second Christmas Day', [datetime]::new($y, 12, 26)))
    # Easter Sunday and Whit Sunday (Brandenburg) are Sundays and therefore never workdays
    $deRp = $de + @(@('Corpus Christi', $easter.AddDays(60)), @('All Saints Day', [datetime]::new($y, 11, 1)))
    $deBb = $de + @(, @('Reformation Day', [datetime]::new($y, 10, 31)))
    $usNj = @(
      @('New Year', (Get-UsObserved ([datetime]::new($y, 1, 1)))), @('MLK Day', (Get-NthWeekday $y 1 ([DayOfWeek]::Monday) 3)),
      @('Presidents Day', (Get-NthWeekday $y 2 ([DayOfWeek]::Monday) 3)), @('Good Friday', $easter.AddDays(-2)),
      @('Memorial Day', (Get-LastWeekday $y 5 ([DayOfWeek]::Monday))),
      @('Juneteenth', (Get-UsObserved ([datetime]::new($y, 6, 19)))), @('Independence Day', (Get-UsObserved ([datetime]::new($y, 7, 4)))),
      @('Labor Day', (Get-NthWeekday $y 9 ([DayOfWeek]::Monday) 1)), @('Columbus Day', (Get-NthWeekday $y 10 ([DayOfWeek]::Monday) 2)),
      @('Election Day', (Get-NthWeekday $y 11 ([DayOfWeek]::Monday) 1).AddDays(1)),
      @('Veterans Day', (Get-UsObserved ([datetime]::new($y, 11, 11)))), @('Thanksgiving', (Get-NthWeekday $y 11 ([DayOfWeek]::Thursday) 4)),
      @('Christmas Day', (Get-UsObserved ([datetime]::new($y, 12, 25)))))
    $rules = @{ 'DE-RP' = $deRp; 'DE-BB' = $deBb; 'US-NJ' = $usNj }
    foreach ($region in $script:HolidayRegions) {
      foreach ($h in $rules[$region]) { $list += [pscustomobject]@{ date = $h[1]; region = $region; name = $h[0] } }
    }
  }
  $list | Where-Object { $_.date -ge $from -and $_.date -lt $to -and (Test-Workday $_.date) } | Sort-Object date, region |
    ForEach-Object { [ordered]@{ date = $_.date.ToString('yyyy-MM-dd'); region = $_.region; name = $_.name } }
}
# One entry per date and name; the regions that share the holiday are joined (DE-BB, DE-RP, US-NJ)
function Get-HolidayGroups($holidays) {
  @($holidays | Group-Object { $_.date + '|' + $_.name } | ForEach-Object {
      [pscustomobject]@{ date = $_.Group[0].date; name = $_.Group[0].name; regions = (@($_.Group | ForEach-Object { $_.region } | Sort-Object) -join ', ') }
    } | Sort-Object date, name)
}

# ---------- Page ----------
function New-AvailabilityMarkdown($data) {
  $ci = $script:Ci
  $invitees = @($data.invitees)
  $withData = @($invitees | Where-Object { -not $_.error })
  $n = $withData.Count
  $first = ConvertFrom-IsoDate $data.rangeStart
  $last = (ConvertFrom-IsoDate $data.rangeEnd).AddDays(-1)
  $sb = [Text.StringBuilder]::new()
  function Add([string]$s) { [void]$sb.AppendLine($s) }

  Add '# Availability'
  Add ''
  Add ('Full-day absences of the invitees of the meeting series **{0}** ({1}) from {2} to {3}.' -f $data.series.subject, $data.series.schedule, $first.ToString('MMM d, yyyy', $ci), $last.ToString('MMM d, yyyy', $ci))
  Add ''
  Add ('- **Source:** Outlook free/busy of the {0} people (invitees and organizer), read on {1}. A time counts as absent when the calendar shows it as *Away* (out of office).' -f $invitees.Count, ([datetime]::Parse($data.collectedAt, $ci)).ToString('MMM d, yyyy HH:mm', $ci))
  Add ('- **Full day:** at least {0} hours *Away* between 06:00 and 24:00 ({1}). Partial days are not shown in the weekly table.' -f ($script:FullDayMinutes / 60), $data.timeZone)
  Add '- **Weekends (Saturday, Sunday) are absent** for everybody and therefore not shown in the weekly table.'
  Add '- Absences come from the calendar entries marked *Away*. The organizer (owner of the Outlook account) is included.'
  $regionLines = @($withData | Group-Object { $_.region } | Sort-Object Name | ForEach-Object { '{0}: {1}' -f $(if ($_.Name -eq 'NONE') { 'NONE (no public holidays)' } else { $_.Name }), (($_.Group | ForEach-Object { $_.name }) -join ', ') })
  $order = @($script:RegionNames.Keys)
  $usedRegions = @($withData | ForEach-Object { $_.region } | Where-Object { $_ -and $_ -ne 'NONE' } | Sort-Object -Unique |
      Sort-Object { $i = $order.IndexOf($_); if ($i -lt 0) { 99 } else { $i } })
  if ($usedRegions.Count) {
    $legend = ($usedRegions | ForEach-Object { if ($script:RegionNames.Contains($_)) { '{0} = {1}' -f $_, $script:RegionNames[$_] } else { $_ } }) -join ', '
    Add ('- **Public holidays count as full-day absences** of the people of the region: {0}. Regions: {1}.' -f ($regionLines -join '; '), $legend)
  }
  else { Add '- **Public holidays are not taken into account** (region NONE: no public holidays).' }
  Add '- The holidays themselves are listed in the table "Public holidays" below the weekly table.'
  Add ''
  Add '## Absences per week'
  Add ''
  Add 'One row per person, one column per calendar week (KW, Monday in brackets). The five characters are Monday to Friday: ■ = absent the whole day (including public holidays), □ = present, · = outside the period. The first character is the Monday of the meeting. The row "Meeting" shows the number of absent people at the Monday meeting.'
  Add ''
  $holidays = @(Get-HolidayGroups $data.holidays)
  $weeks = @(Get-WeekStarts $first $last)
  $isoWeek = { param($d) [Globalization.ISOWeek]::GetWeekOfYear($d) }
  Add ('| Person | {0} |' -f (($weeks | ForEach-Object { 'KW{0}<br>{1}' -f (& $isoWeek $_), $_.ToString('dd.MM.', $ci) }) -join ' | '))
  Add ('|---|{0}|' -f ((@($weeks | ForEach-Object { ':-:' })) -join '|'))
  $meetingCells = foreach ($w in $weeks) {
    $hit = @($data.meetings | Where-Object { (ConvertFrom-IsoDate $_.date) -ge $w -and (ConvertFrom-IsoDate $_.date) -lt $w.AddDays(7) })
    if ($hit.Count) { '{0}/{1}' -f @($hit[0].awayNames).Count, $n } else { '-' }
  }
  Add ('| **Meeting** | {0} |' -f ($meetingCells -join ' | '))
  foreach ($p in $withData) {
    $absent = @(Get-AbsentWorkdays $p)
    $cells = foreach ($w in $weeks) { Format-WeekCell $absent $w $first $last }
    Add ('| {0} | {1} |' -f $p.name, ($cells -join ' | '))
  }
  Add ''
  $noData = @($invitees | Where-Object error)
  if ($noData.Count) { Add ('**No free/busy data (calendar not readable):** {0}.' -f (($noData | ForEach-Object { $_.name }) -join ', ')); Add '' }
  Add '## Public holidays'
  Add ''
  if ($holidays.Count) {
    Add 'Public holidays in the period, sorted by date. They count as full-day absences of the people of the listed regions.'
    Add ''
    Add '| Date | Holiday | Applies to |'
    Add '|---|---|---|'
    foreach ($h in $holidays) { Add ('| {0} | {1} | {2} |' -f (ConvertFrom-IsoDate $h.date).ToString('MMM d, yyyy (ddd)', $ci), $h.name, $h.regions) }
  }
  else { Add 'No public holidays in this period.' }
  $sb.ToString()
}

# Returns the list of problems (empty = valid)
function Test-AvailabilityPage([string]$md, $data) {
  $problems = @()
  foreach ($h in $script:PageHeadings) { if ($md -notmatch ('(?m)^' + [regex]::Escape($h) + '\s*$')) { $problems += "Missing heading '$h'" } }
  if (-not @($data.invitees).Count) { $problems += 'No invitees in the data' }
  if (-not @($data.meetings).Count) { $problems += 'No meetings in the data' }
  $age = (Get-Date) - [datetime]::Parse($data.collectedAt, $script:Ci)
  if ($age.TotalHours -gt 24) { $problems += ('Data is {0:N0} hours old, run 1-Collect.ps1 again' -f $age.TotalHours) }
  $first = ConvertFrom-IsoDate $data.rangeStart
  $last = (ConvertFrom-IsoDate $data.rangeEnd).AddDays(-1)
  foreach ($p in @($data.invitees | Where-Object { -not $_.error })) {
    $row = @($md -split "`n" | Where-Object { $_.StartsWith('| ' + $p.name + ' |') })
    if ($row.Count -ne 1) { $problems += "Weekly table has $($row.Count) rows for $($p.name), expected 1"; continue }
    $expected = @(Get-AbsentWorkdays $p | Where-Object { $d = ConvertFrom-IsoDate $_; $d -ge $first -and $d -le $last }).Count
    $actual = ([regex]::Matches($row[0], '■')).Count
    if ($actual -ne $expected) { $problems += "Weekly table shows $actual absent days for $($p.name), expected $expected" }
  }
  $mRow = @($md -split "`n" | Where-Object { $_.StartsWith('| **Meeting** |') })
  $mCells = if ($mRow.Count -eq 1) { ([regex]::Matches($mRow[0], '\d+/\d+')).Count } else { -1 }
  if ($mCells -ne @($data.meetings).Count) { $problems += "Meeting row of the weekly table has $mCells entries, expected $(@($data.meetings).Count)" }
  $holidayRows = @([regex]::Matches($md, '(?m)^\| \w{3} \d+, \d{4} \(\w{3}\) \|')).Count
  $holidayExpected = @(Get-HolidayGroups $data.holidays).Count
  if ($holidayRows -ne $holidayExpected) { $problems += "Holiday table has $holidayRows rows, expected $holidayExpected" }
  $problems
}
