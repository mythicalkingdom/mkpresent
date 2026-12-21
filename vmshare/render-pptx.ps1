# Run inside the Windows guest (RDPWindows-pptx). Opens every .pptx in the "in" folder of the share with the real
# PowerPoint and writes, for each file, one PNG per slide and a PDF into the "out" folder, so that the Linux side can look at
# what PowerPoint makes of a file mkpresent exported.
#   powershell -ExecutionPolicy Bypass -File Z:\render-pptx.ps1 [-Root Z:\]
# Output is FLAT (<name>-Slide1.PNG, <name>.pdf, render.log): files made by the guest belong to root on the host, and
# a root-owned subfolder could not be cleaned out by the normal user.
param([string]$Root = "Z:\")
$in  = Join-Path $Root "in"
$out = Join-Path $Root "out"
$tmp = Join-Path $env:TEMP "pptx-render"
$log = Join-Path $out "render.log"
Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $tmp | Out-Null
"start $(Get-Date -Format s) as $(whoami)" | Out-File $log -Encoding utf8
try {
  $app = New-Object -ComObject PowerPoint.Application
  "PowerPoint $($app.Version) build $($app.Build)" | Out-File $log -Append -Encoding utf8
  # a probe script put in the in folder runs with $app and $out (used to let PowerPoint write effects itself, to see its XML)
  $probe = Join-Path $in "probe.ps1"
  if (Test-Path $probe) { try { . $probe } catch { "probe failed: $_" | Out-File $log -Append -Encoding utf8 } }
  foreach ($f in Get-ChildItem $in -Filter *.pptx) {
    $work = Join-Path $tmp $f.BaseName
    New-Item -ItemType Directory -Force $work | Out-Null
    try {
      # Open(FileName, ReadOnly, Untitled, WithWindow): read only, no window
      $p = $app.Presentations.Open($f.FullName, -1, 0, 0)
      $n = $p.Slides.Count
      # what PowerPoint understood of each slide's transition (EntryEffect is its own number: 1793 fade ... see ppEntryEffect)
      foreach ($sl in $p.Slides) {
        $t = $sl.SlideShowTransition
        "  slide $($sl.SlideIndex): effect=$($t.EntryEffect) speed=$($t.Speed) advOnTime=$($t.AdvanceOnTime) advTime=$($t.AdvanceTime) hidden=$($t.Hidden)" | Out-File $log -Append -Encoding utf8
      }
      # the animation: each effect PowerPoint finds in the main sequence (type numbers: 1 appear, 10 fade, 2 fly, 22 wipe, 53 zoom ... see MsoAnimEffect)
      foreach ($sl in $p.Slides) {
        foreach ($e in $sl.TimeLine.MainSequence) {
          $par = ""
          try { if ($e.Paragraph -gt 0) { $par = " para=$($e.Paragraph)" } } catch {}
          "  slide $($sl.SlideIndex) anim: shape='$($e.Shape.Name)' type=$($e.EffectType) exit=$($e.Exit) trigger=$($e.Timing.TriggerType) dur=$($e.Timing.Duration) delay=$($e.Timing.TriggerDelayTime) dir=$($e.EffectParameters.Direction)$par unit=$($e.EffectInformation.TextUnitEffect) iterDelay=$($e.Timing.TriggerDelayTime)" | Out-File $log -Append -Encoding utf8
          try { if ($e.Behaviors.Count -gt 0 -and $e.EffectType -eq 0) { "     path: $($e.Behaviors.Item(1).MotionEffect.Path)" | Out-File $log -Append -Encoding utf8 } } catch {}
        }
        foreach ($sq in $sl.TimeLine.InteractiveSequences) {
          foreach ($e in $sq) {
            "  slide $($sl.SlideIndex) interactive: shape='$($e.Shape.Name)' type=$($e.EffectType) trigger=$($e.Timing.TriggerType) clickOn='$($e.Timing.TriggerShape.Name)'" | Out-File $log -Append -Encoding utf8
          }
        }
      }
      $p.Export($work, "PNG", 1280, 720)                       # Slide1.PNG, Slide2.PNG ...
      $p.SaveAs((Join-Path $work "powerpoint.pdf"), 32)        # 32 = ppSaveAsPDF
      $p.Close()
      Get-ChildItem $work | ForEach-Object { Copy-Item $_.FullName (Join-Path $out ($f.BaseName + "-" + $_.Name)) -Force }
      "ok $($f.Name): $n slides" | Out-File $log -Append -Encoding utf8
    } catch {
      "FAILED $($f.Name): $($_.Exception.Message)" | Out-File $log -Append -Encoding utf8
    }
  }
} catch {
  "FAILED to start PowerPoint: $($_.Exception.Message)" | Out-File $log -Append -Encoding utf8
} finally {
  if ($app) { try { $app.Quit() } catch {} }
}
"done $(Get-Date -Format s)" | Out-File $log -Append -Encoding utf8
