<#
  compare_ab.ps1（比較兩組統計）

  輸入：run_benchmark.ps1 產出的 baseline_stats.csv 與 instrumented_stats.csv
  輸出：兩組各項指標的差值／百分比，方便看「多開紀錄」後數字差多少。
  注意：差值 ≠ 證明開機被加速；兩組主要差在是否啟用額外量測。
#>
Param(
  [Parameter(Mandatory = $true)]
  [string]$BaselineStatsCsv,
  [Parameter(Mandatory = $true)]
  [string]$InstrumentedStatsCsv,
  [string]$OutputDir
)

$ErrorActionPreference = "Stop"

function To-Number {
  param([object]$Value)
  $n = 0.0
  if ([double]::TryParse([string]$Value, [ref]$n)) {
    return $n
  }
  return 0.0
}

function ImprovementPercent {
  param(
    [double]$Baseline,
    [double]$Instrumented
  )

  if ($Baseline -le 0) {
    return 0.0
  }

  return (($Baseline - $Instrumented) / $Baseline) * 100.0
}

if (!(Test-Path -Path $BaselineStatsCsv -PathType Leaf)) {
  throw "Baseline stats CSV not found: $BaselineStatsCsv"
}
if (!(Test-Path -Path $InstrumentedStatsCsv -PathType Leaf)) {
  throw "Instrumented stats CSV not found: $InstrumentedStatsCsv"
}

$baselineRows = Import-Csv -Path $BaselineStatsCsv
$instrumentedRows = Import-Csv -Path $InstrumentedStatsCsv

$instrumentedByMetric = @{}
foreach ($row in $instrumentedRows) {
  $instrumentedByMetric[$row.Metric] = $row
}

$abRows = @()
foreach ($b in $baselineRows) {
  if (-not $instrumentedByMetric.ContainsKey($b.Metric)) {
    continue
  }

  $o = $instrumentedByMetric[$b.Metric]
  $baselineMean = To-Number $b.MeanNs
  $instrumentedMean = To-Number $o.MeanNs
  $delta = $instrumentedMean - $baselineMean
  $improve = ImprovementPercent -Baseline $baselineMean -Instrumented $instrumentedMean

  $abRows += [pscustomobject]@{
    Metric               = $b.Metric
    BaselineMeanNs       = [Math]::Round($baselineMean, 2)
    InstrumentedMeanNs   = [Math]::Round($instrumentedMean, 2)
    DeltaNs              = [Math]::Round($delta, 2)
    ImprovementPercent   = [Math]::Round($improve, 2)
  }
}

if ($abRows.Count -eq 0) {
  throw "No overlapping metrics found between baseline and instrumented stats."
}

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
  $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
  $OutputDir = Join-Path (Split-Path -Parent $BaselineStatsCsv) "ab-$stamp"
}

New-Item -Path $OutputDir -ItemType Directory -Force | Out-Null

$abCsv = Join-Path $OutputDir "ab_comparison.csv"
$abRows | Export-Csv -Path $abCsv -NoTypeInformation -Encoding utf8

$md = Join-Path $OutputDir "ab_comparison.md"
$lines = @(
  "# Boot-Time Measurement Comparison (baseline vs instrumented)",
  "",
  "- Baseline: ``$BaselineStatsCsv``",
  "- Instrumented: ``$InstrumentedStatsCsv``",
  "- Generated: $(Get-Date -Format s)",
  "",
  "| Metric | Baseline Mean (ns) | Instrumented Mean (ns) | Delta (ns) | Improvement (%) |",
  "|---|---:|---:|---:|---:|"
)

foreach ($r in $abRows) {
  $lines += "| $($r.Metric) | $($r.BaselineMeanNs) | $($r.InstrumentedMeanNs) | $($r.DeltaNs) | $($r.ImprovementPercent) |"
}

$lines | Set-Content -Path $md -Encoding utf8

Write-Host "Comparison complete (baseline vs instrumented):"
Write-Host "  $abCsv"
Write-Host "  $md"
