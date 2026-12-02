# Reads Configuration.md, validates it and returns the normalized project configuration.
# Single parser of the configuration: the PowerShell scripts dot-source this file, the Python scripts read the
# JSON that Export-Configuration.ps1 writes (generated\project.config.json).
#
#   . "$PSScriptRoot\ProjectConfig.ps1"
#   $cfg = Get-ProjectConfig                 # default: <Setup Project>\Configuration.md
#   $cfg = Get-ProjectConfig -Path x.md      # or environment variable PROJECT_SETUP_CONFIG
#
# Generated files go to the folder "generated" next to the configuration file.

$script:SetupRoot = Split-Path $PSScriptRoot -Parent

function Get-ProjectConfigPath([string]$Path) {
  if (-not $Path) { $Path = $env:PROJECT_SETUP_CONFIG }
  if (-not $Path) { $Path = Join-Path $script:SetupRoot 'Configuration.md' }
  if (-not (Test-Path $Path)) { throw "Configuration file not found: $Path" }
  (Resolve-Path $Path).Path
}

function Split-MdRow([string]$line) {
  $t = $line.Trim()
  if ($t.StartsWith('|')) { $t = $t.Substring(1) }
  if ($t.EndsWith('|')) { $t = $t.Substring(0, $t.Length - 1) }
  # Split on pipes that are not escaped (\|)
  @([regex]::Split($t, '(?<!\\)\|') | ForEach-Object { ($_.Trim() -replace '\\\|', '|').Trim('`').Trim() })
}

function Read-ConfigMarkdown([string]$Path) {
  $lines = Get-Content $Path -Encoding utf8
  $kv = [ordered]@{}; $tables = [ordered]@{}
  $inFence = $false; $inComment = $false; $i = 0
  while ($i -lt $lines.Count) {
    $l = $lines[$i]
    if ($l -match '^\s*(```|~~~)') { $inFence = -not $inFence; $i++; continue }
    if ($inFence) { $i++; continue }
    if ($inComment) { if ($l -match '-->') { $inComment = $false }; $i++; continue }
    if ($l -match '<!--' -and $l -notmatch '-->') { $inComment = $true; $i++; continue }
    if ($l -match '^\s*\|' -and ($i + 1) -lt $lines.Count -and $lines[$i + 1] -match '^\s*\|[\s:\-|]+\|\s*$') {
      $header = Split-MdRow $l
      $rows = @(); $i += 2
      while ($i -lt $lines.Count -and $lines[$i] -match '^\s*\|') { $rows += , (Split-MdRow $lines[$i]); $i++ }
      if ($header[0] -eq 'Parameter') {
        foreach ($r in $rows) { if ($r[0]) { $kv[$r[0]] = if ($r.Count -gt 1) { $r[1] } else { '' } } }
      }
      else {
        $key = $header[0]
        $list = foreach ($r in $rows) {
          $o = [ordered]@{}
          for ($c = 0; $c -lt $header.Count; $c++) { $o[$header[$c]] = if ($c -lt $r.Count) { $r[$c] } else { '' } }
          $o
        }
        $tables[$key] = @($list)
      }
      continue
    }
    $i++
  }
  [pscustomobject]@{ Values = $kv; Tables = $tables }
}

function ConvertTo-Slug([string]$s) {
  $s = $s.ToLowerInvariant() -replace '&', ' and ' -replace '[^a-z0-9]+', '-'
  $s.Trim('-')
}

function Get-ProjectConfig([string]$Path) {
  $Path = Get-ProjectConfigPath $Path
  $raw = Read-ConfigMarkdown $Path
  $v = $raw.Values
  $errors = [Collections.Generic.List[string]]::new()
  $warnings = [Collections.Generic.List[string]]::new()
  $isPlaceholder = { param($x) $x -match '^<.*>$' }
  $get = {
    param([string]$key, [string]$default = '', [switch]$Required)
    $val = if ($v.Contains($key)) { [string]$v[$key] } else { '' }
    if (& $isPlaceholder $val) { $errors.Add("${key}: replace the placeholder '$val'"); return $default }
    if (-not $val) {
      if ($Required) { $errors.Add("${key}: value is required") }
      return $default
    }
    $val
  }
  $list = { param([string]$s) @($s -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
  $bool = {
    param([string]$key, [bool]$default)
    $val = & $get $key
    if (-not $val) { return $default }
    if ($val -match '^(yes|true|1)$') { return $true }
    if ($val -match '^(no|false|0)$') { return $false }
    $errors.Add("${key}: use Yes or No (found '$val')"); $default
  }
  $int = {
    param([string]$key, [int]$default, [int]$min = 0)
    $val = & $get $key
    if (-not $val) { return $default }
    $n = 0
    if (-not [int]::TryParse($val, [ref]$n) -or $n -lt $min) { $errors.Add("${key}: whole number >= $min expected (found '$val')"); return $default }
    $n
  }
  $days = 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'
  $day = {
    param([string]$key, [string]$default)
    $val = & $get $key $default
    $m = $days | Where-Object { $_ -eq $val }
    if (-not $m) { $errors.Add("${key}: English weekday expected (found '$val')"); return $default }
    $m
  }
  $time = {
    param([string]$key, [string]$default)
    $val = & $get $key $default
    if ($val -notmatch '^([01]?\d|2[0-3]):[0-5]\d$') { $errors.Add("${key}: time HH:mm expected (found '$val')"); return $default }
    $p = $val -split ':'; '{0:00}:{1:00}' -f [int]$p[0], [int]$p[1]
  }
  $guid = {
    param([string]$key, [switch]$Required)
    $val = & $get $key -Required:$Required
    if ($val -and $val -notmatch '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$') { $errors.Add("${key}: GUID expected (found '$val')") }
    $val
  }

  # ---- 1. Project
  $name = & $get 'ProjectName' -Required
  $short = & $get 'ProjectShortName' -Required
  if ($short -and $short -notmatch '^[A-Za-z][A-Za-z0-9]{1,15}$') { $errors.Add("ProjectShortName: 2-16 letters/digits, starting with a letter (found '$short')") }

  # ---- 2. Azure DevOps
  $url = (& $get 'ProjectUrl' -Required).TrimEnd('/')
  $org = ''; $proj = ''
  if ($url) {
    if ($url -match '^https://dev\.azure\.com/([^/]+)/([^/?#]+)$') { $org = $Matches[1]; $proj = [uri]::UnescapeDataString($Matches[2]) }
    elseif ($url -match '^https://([^./]+)\.visualstudio\.com/([^/?#]+)$') { $org = $Matches[1]; $proj = [uri]::UnescapeDataString($Matches[2]) }
    else { $errors.Add("ProjectUrl: expected https://dev.azure.com/<organization>/<project> (found '$url')") }
  }
  $devopsTenant = & $guid 'DevOpsTenantId' -Required
  $fp = $short
  $devops = [ordered]@{
    url                      = $(if ($org) { "https://dev.azure.com/$org/$([uri]::EscapeDataString($proj))" } else { $url })
    organization             = $org
    organizationUrl          = "https://dev.azure.com/$org"
    project                  = $proj
    tenantId                 = $devopsTenant
    processName              = (& $get 'ProcessName' "$short Agile")
    rootTeamName             = (& $get 'RootTeamName' "$proj Team")
    wikiName                 = (& $get 'WikiName' "$proj.wiki")
    hideEpicsAndFeatures     = (& $bool 'HideEpicsAndFeatures' $true)
    installPersonasExtension = (& $bool 'InstallPersonasExtension' $true)
    fields                   = [ordered]@{
      rag             = [ordered]@{ ref = "Custom.${fp}RAG"; name = "$fp RAG" }
      ragIcon         = [ordered]@{ ref = "Custom.${fp}RAGIcon"; name = "$fp RAG Icon" }
      riskProbability = [ordered]@{ ref = "Custom.${fp}RiskProbability"; name = "$fp Risk Probability" }
      escalated       = [ordered]@{ ref = "Custom.${fp}Escalated"; name = "$fp Escalated" }
      decidedOn       = [ordered]@{ ref = "Custom.${fp}DecidedOn"; name = "$fp Decided On" }
      decidedBy       = [ordered]@{ ref = "Custom.${fp}DecidedBy"; name = "$fp Decided By" }
    }
    queryFolder              = "Shared Queries/$fp"
    everythingQuery          = "Shared Queries/$fp/Everything"
    workstreamDashboard      = "$fp Status"
    rootDashboard            = "$fp Team Status"
  }

  # ---- 3. Workstreams
  $wsRows = @($raw.Tables['Area name'] | Where-Object { $_ -and ($_.Values -join '') -and -not (& $isPlaceholder $_['Area name']) })
  foreach ($r in @($raw.Tables['Area name'] | Where-Object { $_ -and (& $isPlaceholder $_['Area name']) })) { $errors.Add("Workstreams: replace the placeholder row '$($r['Area name'])'") }
  if ($wsRows.Count -eq 0) { $errors.Add('Workstreams: at least one workstream is required') }
  $workstreams = [Collections.Generic.List[object]]::new()
  foreach ($r in $wsRows) {
    $area = [string]$r['Area name']
    if (-not $area) { $errors.Add('Workstreams: a row has no area name'); continue }
    if ($area -match '[\\/$?*:"&><#%|+]' -or $area -ne $area.Trim() -or $area.Length -gt 255) { $errors.Add("Workstreams: area name '$area' contains invalid characters (\ / `$ ? * : `" & > < # % | +)") }
    $display = if ($r['Display name']) { $r['Display name'] } else { $area }
    $slug = if ($r['Slug']) { $r['Slug'] } else { ConvertTo-Slug $area }
    if ($slug -notmatch '^[a-z0-9][a-z0-9-]*$') { $errors.Add("Workstreams: slug '$slug' must be lowercase letters, digits and '-'") }
    $channel = if ($r['Channel name']) { $r['Channel name'] } else { ($display -replace '&', ' and ' -replace '[~#%*{}+/\\:<>?|''".]', ' ' -replace '\s+', ' ').Trim() }
    if ($channel -match '[~#%&*{}+/\\:<>?|''"]' -or $channel.Length -gt 50) { $errors.Add("Workstreams: channel name '$channel' is invalid for Teams (max. 50 characters, no ~ # % & * { } + / \ : < > ? | ' `")") }
    $mail = [string]$r['Mail group']
    if ($mail -and $mail -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') { $errors.Add("Workstreams: mail group '$mail' of '$area' is not an email address") }
    $workstreams.Add([ordered]@{
        areaName = $area; displayName = $display; slug = $slug
        areaPath = "$proj\$area"
        lead = [string]$r['Lead']; leadEmail = [string]$r['Lead email']; mailGroup = $mail
        channelName = $channel; domain = [string]$r['Domain']
      })
  }
  foreach ($k in 'areaName', 'slug', 'channelName') {
    $dup = $workstreams | Group-Object { $_[$k].ToLowerInvariant() } | Where-Object Count -gt 1
    foreach ($d in $dup) { $errors.Add("Workstreams: duplicate $k '$($d.Name)'") }
  }

  # ---- 4. Teams
  $m365Tenant = & $guid 'M365TenantId'
  if (-not $m365Tenant) { $m365Tenant = $devopsTenant }
  $teamMode = & $get 'TeamMode' 'Existing'
  if ($teamMode -notin 'Create', 'Existing') { $errors.Add("TeamMode: Create or Existing expected (found '$teamMode')") }
  $testChannel = & $get 'TestChannelName' ''
  $teams = [ordered]@{
    tenantId                  = $m365Tenant
    mode                      = $teamMode
    teamName                  = (& $get 'TeamName' -Required)
    teamGroupId               = (& $guid 'TeamGroupId')
    description               = (& $get 'TeamDescription' "Collaboration space of the project $name")
    owners                    = @(& $list (& $get 'TeamOwners'))
    testChannelName           = $testChannel
    createChannelTabs         = (& $bool 'CreateChannelTabs' $true)
    additionalChannelTabs     = @(& $list (& $get 'AdditionalChannelTabs') | ForEach-Object {
        $p = $_ -split '\s*->\s*', 2
        if ($p.Count -ne 2 -or $p[1] -notmatch '^https://') { $errors.Add("AdditionalChannelTabs: '$_' must be 'Name -> https://...'") }
        else { [ordered]@{ name = $p[0].Trim(); url = $p[1].Trim() } }
      })
    createWorkstreamTags      = (& $bool 'CreateWorkstreamTags' $true)
    syncMailGroupsToTeam      = (& $bool 'SyncMailGroupsToTeam' $false)
    excludedUpnPatterns       = @(& $list (& $get 'ExcludedUpnPatterns' '#ext#') | ForEach-Object { $_.ToLowerInvariant() })
    accessRequestRecipients   = @(& $list (& $get 'AccessRequestRecipients'))
    accessRequestResourceName = (& $get 'AccessRequestResourceName')
    accessRequestResourceUrl  = (& $get 'AccessRequestResourceUrl')
  }
  if ($teams.syncMailGroupsToTeam -and -not ($workstreams | Where-Object { $_.mailGroup })) { $warnings.Add('SyncMailGroupsToTeam is Yes, but no workstream has a mail group.') }
  if ($teams.accessRequestRecipients.Count -and -not $teams.syncMailGroupsToTeam) { $warnings.Add('AccessRequestRecipients is only used by the group sync flow (SyncMailGroupsToTeam = Yes).') }

  # ---- 5. Status reporting
  $amber = & $int 'AgingAmberDays' 10 1
  $red = & $int 'AgingRedDays' 20 1
  if ($red -le $amber) { $errors.Add('AgingRedDays must be greater than AgingAmberDays') }
  $esc = @(& $list (& $get 'EscalationLevels' 'No; ProjectCore; SteerCo'))
  if ($esc.Count -lt 2) { $errors.Add('EscalationLevels: at least two values expected') }
  $status = [ordered]@{
    cardDay                     = (& $day 'StatusCardDay' 'Thursday')
    cardTime                    = (& $time 'StatusCardTime' '17:00')
    deadlineDay                 = (& $day 'StatusDeadlineDay' 'Friday')
    deadlineTime                = (& $time 'StatusDeadlineTime' '18:00')
    flowTimeZone                = (& $get 'FlowTimeZone' 'W. Europe Standard Time')
    timeZoneLabel               = (& $get 'TimeZoneLabel' 'CE(S)T')
    cardTimeoutDays             = (& $int 'StatusCardTimeoutDays' 3 1)
    agingAmberDays              = $amber
    agingRedDays                = $red
    escalationLevels            = $esc
    notifyOnCreateWorkItemTypes = @(& $list (& $get 'NotifyOnCreateWorkItemTypes' ''))
    powerPlatformEnvironment    = (& $get 'PowerPlatformEnvironment' "Default-$m365Tenant")
    flowNamePrefix              = (& $get 'FlowNamePrefix' $short)
  }

  # ---- 6. Meetings
  $variant = & $int 'GovernanceVariant' 1 1
  if ($variant -notin 1, 2) { $errors.Add("GovernanceVariant: 1 or 2 expected (found '$variant')") }
  $domains = @()
  if ($variant -eq 2) {
    $dRows = @($raw.Tables['Domain'] | Where-Object { $_ -and $_['Domain'] })
    foreach ($r in $dRows) {
      if (& $isPlaceholder $r['Domain']) { $errors.Add("Domains: replace the placeholder row '$($r['Domain'])'"); continue }
      $members = @(& $list $r['Workstreams'])
      foreach ($m in $members) { if (-not ($workstreams | Where-Object { $_.areaName -eq $m })) { $errors.Add("Domains: '$m' in domain '$($r['Domain'])' is not an area name of section 3") } }
      $domains += [ordered]@{ name = $r['Domain']; lead = $r['Domain lead']; workstreams = $members }
    }
    if (-not $domains) { $errors.Add('GovernanceVariant 2 needs at least one domain in the domain table') }
  }
  $meetings = [ordered]@{
    variant                    = $variant
    governanceMeetingName      = (& $get 'GovernanceMeetingName' 'Core Jour Fixe')
    governanceMeetingDay       = (& $day 'GovernanceMeetingDay' 'Monday')
    governanceMeetingTime      = (& $time 'GovernanceMeetingTime' '13:30')
    governanceMeetingMinutes   = (& $int 'GovernanceMeetingMinutes' 60 30)
    steeringCommitteeName      = (& $get 'SteeringCommitteeName' 'Steering Committee')
    steeringCommitteeShortName = (& $get 'SteeringCommitteeShortName' 'SteerCo')
    steeringCommitteeCadence   = (& $get 'SteeringCommitteeCadence' 'monthly + ad hoc')
    executiveBoardName         = (& $get 'ExecutiveBoardName')
    projectSponsor             = (& $get 'ProjectSponsor')
    projectLead                = (& $get 'ProjectLead')
    projectManager             = (& $get 'ProjectManager')
    decisionOwner              = (& $get 'DecisionOwner' 'PM/PL')
    escalationBusinessDays     = (& $int 'EscalationBusinessDays' 5 1)
    domains                    = @($domains)
  }

  # ---- 7. Weekly report
  $root = & $get 'WikiRoot' '/Project-State'
  $testRoot = & $get 'WikiTestRoot' '/Project-State-Test'
  $hb = & $get 'HandbookRoot' '/Project-Handbook'
  foreach ($p in @(@('WikiRoot', $root), @('WikiTestRoot', $testRoot), @('HandbookRoot', $hb))) { if ($p[1] -notmatch '^/[^/]') { $errors.Add("$($p[0]): wiki path must start with '/' (found '$($p[1])')") } }
  $chatLang = & $get 'ChatLanguage' 'English'
  $weekly = [ordered]@{
    wikiRoot       = $root
    wikiTestRoot   = $testRoot
    agendaPageName = (& $get 'AgendaPageName' 'Governance Meeting')
    handbookRoot   = $hb
    periodDays     = (& $int 'PeriodDays' 7 1)
    staleDays      = (& $int 'StaleDays' 14 1)
    queryId        = (& $guid 'QueryId')
    chatLanguage   = $chatLang
    triggerPhrases = @(& $list (& $get 'TriggerPhrases' 'create the weekly report; weekly report; update project state'))
  }

  # ---- 8. State model
  $types = 'Risk', 'Blocker', 'Decision', 'Workstream Status'
  $stateModel = [ordered]@{}; foreach ($t in $types) { $stateModel[$t] = [Collections.Generic.List[object]]::new() }
  foreach ($r in @($raw.Tables['Work item type'])) {
    if (-not $r -or -not $r['State']) { continue }
    $t = $r['Work item type']
    if ($t -notin $types) { $errors.Add("State model: unknown work item type '$t' (allowed: $($types -join ', '))"); continue }
    $cat = $r['Category']
    if ($cat -notin 'Proposed', 'InProgress', 'Resolved', 'Completed') { $errors.Add("State model: category of $t/$($r['State']) must be Proposed, InProgress, Resolved or Completed"); continue }
    $yn = { param($x) [string]$x -match '^(yes|true|1)$' }
    $color = if ($r['Color']) { $r['Color'].TrimStart('#') } else { 'b2b2b2' }
    if ($color -notmatch '^[0-9a-fA-F]{6}$') { $errors.Add("State model: color of $t/$($r['State']) must be 6 hex digits") }
    $stateModel[$t].Add([ordered]@{ name = $r['State']; category = $cat; open = (& $yn $r['Open']); active = (& $yn $r['Active']); promote = (& $yn $r['Promote']); color = $color.ToLowerInvariant() })
  }
  foreach ($t in $types) {
    $s = $stateModel[$t]
    if (-not $s.Count) { $errors.Add("State model: no states for '$t'"); continue }
    $prop = @($s | Where-Object { $_.category -eq 'Proposed' })
    if ($prop.Count -ne 1 -or $prop[0].name -ne 'New') { $errors.Add("State model: '$t' needs exactly one Proposed state named 'New'") }
    if (@($s | Where-Object { $_.category -eq 'Completed' }).Count -ne 1) { $errors.Add("State model: '$t' needs exactly one Completed state") }
    if (@($s | Where-Object { $_.promote }).Count -gt 1) { $errors.Add("State model: '$t' has more than one Promote state") }
    if (@($s | Where-Object { $_.promote -and $_.category -ne 'InProgress' }).Count) { $errors.Add("State model: the Promote state of '$t' must be InProgress") }
    $dup = $s | Group-Object { $_.name } | Where-Object Count -gt 1
    foreach ($d in $dup) { $errors.Add("State model: duplicate state '$($d.Name)' for '$t'") }
  }
  if (-not ($stateModel['Workstream Status'] | Where-Object { $_.name -eq 'Active' })) { $errors.Add("State model: 'Workstream Status' needs a state 'Active'") }

  # ---- 9. Availability report (optional)
  $availRegions = 'DE-RP', 'DE-BB', 'US-NJ', 'NONE'
  $availOn = & $bool 'AvailabilityEnabled' $false
  $availAccount = & $get 'AvailabilityAccount'
  if ($availOn) {
    if (-not $availAccount) { $errors.Add('AvailabilityAccount: value is required when AvailabilityEnabled is Yes') }
    elseif ($availAccount -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') { $errors.Add("AvailabilityAccount: email address expected (found '$availAccount')") }
  }
  $availPage = & $get 'AvailabilityWikiPage' '/Availability'
  if ($availPage -notmatch '^/[^/]') { $errors.Add("AvailabilityWikiPage: wiki path must start with '/' (found '$availPage')") }
  $availDefault = & $get 'AvailabilityDefaultRegion' 'NONE'
  if ($availDefault -notin $availRegions) { $errors.Add("AvailabilityDefaultRegion: one of $($availRegions -join ', ') expected (found '$availDefault')") }
  $availPeople = foreach ($r in @($raw.Tables['Person'] | Where-Object { $_ -and $_['Person'] })) {
    if (& $isPlaceholder $r['Person']) { if ($availOn) { $errors.Add("Availability: replace the placeholder row '$($r['Person'])'") }; continue }
    if ($r['Region'] -notin $availRegions) { $errors.Add("Availability: region of '$($r['Person'])' must be one of $($availRegions -join ', ') (found '$($r['Region'])')"); continue }
    [ordered]@{ name = $r['Person']; region = $r['Region'] }
  }
  foreach ($d in @($availPeople | Group-Object { $_.name.ToLowerInvariant() } | Where-Object Count -gt 1)) { $errors.Add("Availability: duplicate person '$($d.Name)'") }
  $availability = [ordered]@{
    enabled        = $availOn
    account        = $availAccount
    series         = (& $get 'AvailabilitySeries' $(& $get 'GovernanceMeetingName' 'Core Jour Fixe'))
    wikiPage       = $availPage
    months         = (& $int 'AvailabilityMonths' 3 1)
    defaultRegion  = $availDefault
    triggerPhrases = @(& $list (& $get 'AvailabilityTriggerPhrases' 'create the availability report; update availability; update absences'))
    personRegions  = @($availPeople)
  }

  # ---- 10. Anaqua sync (optional)
  $anaquaOn = & $bool 'AnaquaSyncEnabled' $false
  $streamMap = foreach ($r in @($raw.Tables['Anaqua stream'] | Where-Object { $_ -and $_['Anaqua stream'] })) {
    if (& $isPlaceholder $r['Anaqua stream']) { if ($anaquaOn) { $errors.Add("Anaqua sync: replace the placeholder row '$($r['Anaqua stream'])'") }; continue }
    $target = [string]$r['Workstream']
    if ($target -and -not ($workstreams | Where-Object { $_.areaName -eq $target })) { $errors.Add("Anaqua sync: workstream '$target' of stream '$($r['Anaqua stream'])' is not an area name of section 3") }
    [ordered]@{ stream = $r['Anaqua stream']; workstream = $target }
  }
  foreach ($d in @($streamMap | Group-Object { $_.stream.ToLowerInvariant() } | Where-Object Count -gt 1)) { $errors.Add("Anaqua sync: duplicate stream '$($d.Name)'") }
  $anaqua = [ordered]@{
    enabled          = $anaquaOn
    itemType         = (& $get 'AnaquaItemType' 'Anaqua Item')
    exportFileName   = (& $get 'AnaquaExportFileName' 'Project_Tracker_Export.xml')
    exportSubPath    = (& $get 'AnaquaExportSubPath' 'Project Tracker daily extract')
    syncFolderFilter = (& $get 'AnaquaSyncFolderFilter' 'Anaqua*')
    triggerPhrases   = @(& $list (& $get 'AnaquaTriggerPhrases' 'Anaqua Import; Anaqua Tracker importieren; Project Tracker importieren'))
    streamMap        = @($streamMap)
  }

  $unknown = @($v.Keys | Where-Object { $_ -notin @(
        'ProjectName', 'ProjectShortName', 'ProjectDescription', 'ProjectUrl', 'DevOpsTenantId', 'ProcessName', 'RootTeamName', 'WikiName', 'HideEpicsAndFeatures', 'InstallPersonasExtension',
        'M365TenantId', 'TeamMode', 'TeamName', 'TeamGroupId', 'TeamDescription', 'TeamOwners', 'TestChannelName', 'CreateChannelTabs', 'AdditionalChannelTabs', 'CreateWorkstreamTags', 'SyncMailGroupsToTeam', 'ExcludedUpnPatterns',
        'AccessRequestRecipients', 'AccessRequestResourceName', 'AccessRequestResourceUrl',
        'StatusCardDay', 'StatusCardTime', 'StatusDeadlineDay', 'StatusDeadlineTime', 'FlowTimeZone', 'TimeZoneLabel', 'StatusCardTimeoutDays', 'AgingAmberDays', 'AgingRedDays', 'EscalationLevels', 'NotifyOnCreateWorkItemTypes', 'PowerPlatformEnvironment', 'FlowNamePrefix',
        'GovernanceVariant', 'GovernanceMeetingName', 'GovernanceMeetingDay', 'GovernanceMeetingTime', 'GovernanceMeetingMinutes', 'SteeringCommitteeName', 'SteeringCommitteeShortName', 'SteeringCommitteeCadence', 'ExecutiveBoardName', 'ProjectSponsor', 'ProjectLead', 'ProjectManager', 'DecisionOwner', 'EscalationBusinessDays',
        'WikiRoot', 'WikiTestRoot', 'AgendaPageName', 'HandbookRoot', 'PeriodDays', 'StaleDays', 'QueryId', 'ChatLanguage', 'TriggerPhrases',
        'AvailabilityEnabled', 'AvailabilityAccount', 'AvailabilitySeries', 'AvailabilityWikiPage', 'AvailabilityMonths', 'AvailabilityDefaultRegion', 'AvailabilityTriggerPhrases',
        'AnaquaSyncEnabled', 'AnaquaItemType', 'AnaquaExportFileName', 'AnaquaExportSubPath', 'AnaquaSyncFolderFilter', 'AnaquaTriggerPhrases') })
  foreach ($u in $unknown) { $warnings.Add("Unknown parameter '$u' (ignored)") }

  $configDir = Split-Path $Path -Parent
  [pscustomobject][ordered]@{
    configPath      = $Path
    setupRoot       = $script:SetupRoot
    generatedDir    = (Join-Path $configDir 'generated')
    project         = [ordered]@{ name = $name; shortName = $short; description = (& $get 'ProjectDescription') }
    devops          = $devops
    workstreams     = @($workstreams)
    teams           = $teams
    statusReporting = $status
    meetings        = $meetings
    weeklyReport    = $weekly
    availability    = $availability
    anaqua          = $anaqua
    stateModel      = $stateModel
    errors          = @($errors)
    warnings        = @($warnings)
  }
}

# Throws with the full error list if the configuration is invalid.
function Get-ValidProjectConfig([string]$Path) {
  $cfg = Get-ProjectConfig $Path
  foreach ($w in $cfg.warnings) { Write-Warning $w }
  if ($cfg.errors.Count) { throw ("Configuration.md has $($cfg.errors.Count) problem(s):`n - " + ($cfg.errors -join "`n - ") + "`nFix them in $($cfg.configPath).") }
  $cfg
}

# Replaces {{Token}} placeholders with configuration values (used for prompts and the skill).
function Get-ConfigTokens($cfg) {
  $m = $cfg.meetings; $w = $cfg.weeklyReport; $s = $cfg.statusReporting
  [ordered]@{
    ProjectName                = $cfg.project.name
    ProjectShortName           = $cfg.project.shortName
    Organization               = $cfg.devops.organization
    Project                    = $cfg.devops.project
    ProjectUrl                 = $cfg.devops.url
    DevOpsTenantId             = $cfg.devops.tenantId
    WikiName                   = $cfg.devops.wikiName
    WikiRoot                   = $w.wikiRoot
    WikiTestRoot               = $w.wikiTestRoot
    AgendaPageName             = $w.agendaPageName
    PeriodDays                 = [string]$w.periodDays
    StaleDays                  = [string]$w.staleDays
    ChatLanguage               = $w.chatLanguage
    WorkstreamCount            = [string]@($cfg.workstreams).Count
    GovernanceMeetingName      = $m.governanceMeetingName
    GovernanceMeetingDay       = $m.governanceMeetingDay
    GovernanceMeetingTime      = $m.governanceMeetingTime
    GovernanceMeetingMinutes   = [string]$m.governanceMeetingMinutes
    TimeZoneLabel              = $s.timeZoneLabel
    SteeringCommitteeName      = $m.steeringCommitteeName
    SteeringCommitteeShortName = $m.steeringCommitteeShortName
    DecisionOwner              = $m.decisionOwner
    RagField                   = $cfg.devops.fields.rag.ref
    AvailabilityWikiPage       = $cfg.availability.wikiPage
    AvailabilityWikiTestPage   = "$($cfg.availability.wikiPage)-Test"
    AvailabilitySeries         = $cfg.availability.series
    AnaquaItemType             = $cfg.anaqua.itemType
    AnaquaExportFileName       = $cfg.anaqua.exportFileName
    AnaquaExportSubPath        = $cfg.anaqua.exportSubPath
  }
}
function Expand-ConfigTokens([string]$text, $tokens) {
  foreach ($k in $tokens.Keys) { $text = $text.Replace("{{$k}}", [string]$tokens[$k]) }
  $text
}
