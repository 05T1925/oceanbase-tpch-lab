<#
.SYNOPSIS
  Word export and page-by-page layout QA for the lab report (P9).

.DESCRIPTION
  Opens a TEMPORARY COPY of the report docx in an invisible Word instance (COM), updates the TOC and
  all other fields, repaginates, collects page-layout facts and exports a PDF. The original docx is
  never opened or modified; the copy is closed without saving and deleted.

  Facts collected (judged by report/word_qa.py, which writes logs/report/word_qa.log):
    - total pages (ComputeStatistics(2)) and the page of every level-1/2/3 heading;
    - for every level-2/3 heading: page of its end vs page of the start of the next paragraph
      (different => the heading is the last line of its page);
    - for every inline picture (and every missing-screenshot placeholder paragraph): its page vs the
      start page of the next paragraph (the figure caption), plus picture size vs usable page height;
    - for every top-level table: the paragraph right before it (table caption or a lead paragraph
      ending with a full-width colon), its end page vs the start page of the table, first-row pages.
  PDF export: OptimizeFor = print, CreateBookmarks = headings, document structure tags kept.
  -SkipChecks: only update fields, repaginate, count pages and export the PDF (steps 3-5 skipped).

  Safety:
    - refuses to start when any WINWORD process exists (never touches the user's Word);
    - Visible = false, DisplayAlerts = none, AddToRecentFiles = false;
    - Close without saving and Quit + COM release in finally (with -SaveDocx the updated copy is saved
      to that NEW path first; the input docx is still untouched).

  This file is ASCII-only on purpose (Windows PowerShell 5.1 reads BOM-less scripts as ANSI).
  Non-ASCII literals are built from char codes. All paths come in as parameters.

.EXAMPLE
  pwsh -NoProfile -File report/word_export.ps1 -Docx report/out/<name>.docx -Pdf report/out/<name>.pdf -Json report/out/word_qa.json
  python report/word_qa.py
#>
param(
    [Parameter(Mandatory = $true)][string]$Docx,
    [Parameter(Mandatory = $true)][string]$Pdf,
    [Parameter(Mandatory = $true)][string]$Json,
    [int]$TextChars = 40,
    [switch]$SkipChecks,
    # Optional: also save the field-updated copy (TOC with real page numbers) as a NEW docx at this path.
    # The input docx is still never opened or modified; this path must differ from -Docx.
    [string]$SaveDocx = ''
)
Set-StrictMode -Version 2
$ErrorActionPreference = 'Stop'

function Stamp([string]$msg) { Write-Host ((Get-Date).ToString('HH:mm:ss') + '  ' + $msg) }
function FullPath([string]$p) { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($p) }
function Clip([string]$s) {
    if ($null -eq $s) { return '' }
    $s = $s -replace "[\r\n\a\x07\x0b\x0c]", ' '
    $s = $s.Trim()
    if ($s.Length -gt $TextChars) { $s = $s.Substring(0, $TextChars) }
    return $s
}
function StartPage($range) {
    $r = $range.Duplicate
    $r.Collapse(1) | Out-Null          # wdCollapseStart
    return [int]$r.Information(3)      # wdActiveEndPageNumber (physical page)
}

$docxFull = (Resolve-Path -LiteralPath $Docx).Path
$pdfFull = FullPath $Pdf
$jsonFull = FullPath $Json
$saveFull = ''
if ($SaveDocx -ne '') {
    $saveFull = FullPath $SaveDocx
    if ($saveFull -eq $docxFull) { Write-Host '-SaveDocx must differ from -Docx. Nothing was done.'; exit 2 }
}

# ---- 1. never touch the user's Word
$running = @(Get-Process -Name WINWORD -ErrorAction SilentlyContinue)
if ($running.Count -gt 0) {
    Write-Host ('WINWORD is already running (PID ' + (($running | ForEach-Object { $_.Id }) -join ', ') + ').')
    Write-Host 'Please close Word and run again. Nothing was done.'
    exit 3
}

$free0 = [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1024)
$work = Join-Path ([IO.Path]::GetTempPath()) ('p9_word_qa_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
$copy = Join-Path $work 'report.docx'
$tmpPdf = Join-Path $work 'report.pdf'
Copy-Item -LiteralPath $docxFull -Destination $copy
Stamp ('copy -> ' + $copy + '  (free memory ' + $free0 + ' MB)')

$t0 = Get-Date
$timing = [ordered]@{}
$word = $null
$doc = $null
$wordPid = $null
$quitOk = $false
$result = [ordered]@{
    docx            = $docxFull
    docx_bytes      = (Get-Item -LiteralPath $docxFull).Length
    docx_mtime      = (Get-Item -LiteralPath $docxFull).LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
    pdf             = $pdfFull
    started         = $t0.ToString('yyyy-MM-dd HH:mm:ss')
    free_memory_mb  = $free0
}
$ph = [string]([char]0x3010) + [char]0x622A + [char]0x56FE + [char]0x5F85 + [char]0x8865   # placeholder prefix

try {
    $word = New-Object -ComObject Word.Application
    $wp = @(Get-Process -Name WINWORD -ErrorAction SilentlyContinue)
    if ($wp.Count -eq 1) { $wordPid = $wp[0].Id }
    $word.Visible = $false
    $word.DisplayAlerts = 0                # wdAlertsNone
    $result.word_version = [string]$word.Version
    Stamp ('Word ' + $word.Version + ' started (PID ' + $wordPid + ')')

    # Open(FileName, ConfirmConversions, ReadOnly, AddToRecentFiles)
    $doc = $word.Documents.Open($copy, $false, $false, $false)
    $timing.open_s = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
    Stamp 'opened'

    # ---- 2. fields, TOC, pagination
    $t = Get-Date
    $result.fields = [int]$doc.Fields.Count
    $result.fields_update_rc = [int]$doc.Fields.Update()      # 0 = no error
    $ntoc = [int]$doc.TablesOfContents.Count
    for ($i = 1; $i -le $ntoc; $i++) { $doc.TablesOfContents.Item($i).Update() }
    $doc.Repaginate()
    for ($i = 1; $i -le $ntoc; $i++) { $doc.TablesOfContents.Item($i).UpdatePageNumbers() }
    $doc.Repaginate()
    $result.tocs = $ntoc
    if ($ntoc -gt 0) { $result.toc_paragraphs = [int]$doc.TablesOfContents.Item(1).Range.Paragraphs.Count }
    $result.pages = [int]$doc.ComputeStatistics(2)             # wdStatisticPages
    $result.sections = [int]$doc.Sections.Count
    $timing.fields_paginate_s = [math]::Round(((Get-Date) - $t).TotalSeconds, 1)
    Stamp ('fields updated, pages = ' + $result.pages)

    $psu = $doc.Sections.Item($doc.Sections.Count).PageSetup
    $result.page = [ordered]@{
        height_pt = [double]$psu.PageHeight; width_pt = [double]$psu.PageWidth
        top_pt = [double]$psu.TopMargin; bottom_pt = [double]$psu.BottomMargin
        left_pt = [double]$psu.LeftMargin; right_pt = [double]$psu.RightMargin
        usable_height_pt = [double]($psu.PageHeight - $psu.TopMargin - $psu.BottomMargin)
        usable_width_pt = [double]($psu.PageWidth - $psu.LeftMargin - $psu.RightMargin)
    }

    $result.checks = (-not $SkipChecks)
    if (-not $SkipChecks) {
    # ---- 3. headings (walk all paragraphs once)
    $t = Get-Date
    $heads = New-Object System.Collections.ArrayList
    $nPara = 0
    $p = $doc.Paragraphs.First
    while ($null -ne $p) {
        $nPara++
        $lvl = [int]$p.OutlineLevel
        if ($lvl -le 3) {
            $r = $p.Range
            $h = [ordered]@{
                level = $lvl; text = (Clip $r.Text)
                start_page = (StartPage $r); end_page = [int]$r.Information(3)
                shown_page = [int]$r.Information(1)        # wdActiveEndAdjustedPageNumber (footer number)
            }
            $n = $p.Next()
            if ($null -ne $n) {
                $h.next_text = (Clip $n.Range.Text)
                $h.next_start_page = (StartPage $n.Range)
                $h.next_in_table = [bool]$n.Range.Information(12)   # wdWithInTable
            }
            [void]$heads.Add($h)
        }
        $p = $p.Next()
    }
    $result.paragraphs = $nPara
    $result.headings = $heads
    $timing.headings_s = [math]::Round(((Get-Date) - $t).TotalSeconds, 1)
    Stamp ('headings: ' + $heads.Count + ' of ' + $nPara + ' paragraphs')

    # ---- 4. pictures and placeholders
    $t = Get-Date
    $pics = New-Object System.Collections.ArrayList
    $nShapes = [int]$doc.InlineShapes.Count
    for ($i = 1; $i -le $nShapes; $i++) {
        $s = $doc.InlineShapes.Item($i)
        $r = $s.Range
        $para = $r.Paragraphs.Item(1)
        $o = [ordered]@{
            index = $i; kind = 'picture'
            page = [int]$r.Information(3); shown_page = [int]$r.Information(1)
            width_pt = [double]$s.Width; height_pt = [double]$s.Height
            para_start_page = (StartPage $para.Range); para_end_page = [int]$para.Range.Information(3)
        }
        $n = $para.Next()
        if ($null -ne $n) { $o.next_text = (Clip $n.Range.Text); $o.next_start_page = (StartPage $n.Range); $o.next_end_page = [int]$n.Range.Information(3) }
        [void]$pics.Add($o)
    }
    $rng = $doc.Content
    $f = $rng.Find
    $f.ClearFormatting()
    $f.Text = $ph
    $f.Forward = $true
    $f.Wrap = 0                            # wdFindStop
    $f.MatchWildcards = $false
    $guard = 0
    while ($f.Execute() -and $guard -lt 500) {
        $guard++
        $para = $rng.Paragraphs.Item(1)
        $o = [ordered]@{
            index = $guard; kind = 'placeholder'; text = (Clip $para.Range.Text)
            page = (StartPage $para.Range); para_start_page = (StartPage $para.Range); para_end_page = [int]$para.Range.Information(3)
        }
        $n = $para.Next()
        if ($null -ne $n) { $o.next_text = (Clip $n.Range.Text); $o.next_start_page = (StartPage $n.Range); $o.next_end_page = [int]$n.Range.Information(3) }
        [void]$pics.Add($o)
        $rng.SetRange($para.Range.End, $doc.Content.End)
        $f = $rng.Find
        $f.ClearFormatting(); $f.Text = $ph; $f.Forward = $true; $f.Wrap = 0; $f.MatchWildcards = $false
    }
    $result.pictures = $pics
    $timing.pictures_s = [math]::Round(((Get-Date) - $t).TotalSeconds, 1)
    Stamp ('pictures: ' + $nShapes + ' inline shapes, ' + $guard + ' placeholders')

    # ---- 5. tables (top level)
    $t = Get-Date
    $tabs = New-Object System.Collections.ArrayList
    $nTab = [int]$doc.Tables.Count
    for ($i = 1; $i -le $nTab; $i++) {
        $tb = $doc.Tables.Item($i)
        $r = $tb.Range
        $o = [ordered]@{
            index = $i; rows = [int]$tb.Rows.Count
            start_page = (StartPage $r); end_page = [int]$r.Information(3); shown_page = [int]$r.Information(1)
            header_rows_repeat = $false
        }
        try {
            $row1 = $tb.Rows.Item(1)
            $o.row1_start_page = (StartPage $row1.Range); $o.row1_end_page = [int]$row1.Range.Information(3)
            $o.header_rows_repeat = [bool]($row1.HeadingFormat -ne 0)
        } catch { $o.row1_error = $_.Exception.Message }
        $prev = $r.Paragraphs.Item(1).Previous()
        if ($null -ne $prev) {
            $o.prev_text = (Clip $prev.Range.Text)
            $o.prev_tail = ($prev.Range.Text -replace "[\r\a]", '').Trim()
            if ($o.prev_tail.Length -gt 3) { $o.prev_tail = $o.prev_tail.Substring($o.prev_tail.Length - 3) }
            $o.prev_end_page = [int]$prev.Range.Information(3)
            $o.prev_in_table = [bool]$prev.Range.Information(12)
        }
        [void]$tabs.Add($o)
    }
    $result.tables = $tabs
    $timing.tables_s = [math]::Round(((Get-Date) - $t).TotalSeconds, 1)
    Stamp ('tables: ' + $nTab)
    }   # end if (-not $SkipChecks)

    # ---- 6. PDF
    $t = Get-Date
    # ExportAsFixedFormat(OutputFileName, ExportFormat=PDF(17), OpenAfterExport, OptimizeFor=Print(0), Range=AllDocument(0),
    #   From, To, Item=DocumentContent(0), IncludeDocProps, KeepIRM, CreateBookmarks=Headings(1), DocStructureTags,
    #   BitmapMissingFonts, UseISO19005_1)
    $doc.ExportAsFixedFormat($tmpPdf, 17, $false, 0, 0, 1, 1, 0, $true, $true, 1, $true, $true, $false)
    $timing.pdf_s = [math]::Round(((Get-Date) - $t).TotalSeconds, 1)
    Copy-Item -LiteralPath $tmpPdf -Destination $pdfFull -Force
    $result.pdf_bytes = (Get-Item -LiteralPath $pdfFull).Length
    Stamp ('pdf exported: ' + $result.pdf_bytes + ' bytes')

    # ---- 7. optional: keep the field-updated copy (TOC page numbers filled in)
    if ($saveFull -ne '') {
        $tmpSaved = Join-Path $work 'saved.docx'
        $doc.SaveAs2($tmpSaved, 16)        # wdFormatXMLDocument (docx)
        $doc.Close(0); [void][Runtime.InteropServices.Marshal]::ReleaseComObject($doc); $doc = $null
        Copy-Item -LiteralPath $tmpSaved -Destination $saveFull -Force
        $result.saved_docx = $saveFull
        $result.saved_docx_bytes = (Get-Item -LiteralPath $saveFull).Length
        Stamp ('field-updated docx saved: ' + $result.saved_docx_bytes + ' bytes')
    }
    $result.ok = $true
}
catch {
    $result.ok = $false
    $result.error = $_.Exception.Message
    Stamp ('ERROR: ' + $_.Exception.Message)
}
finally {
    if ($null -ne $doc) {
        try { $doc.Close(0) } catch { Stamp ('close failed: ' + $_.Exception.Message) }   # wdDoNotSaveChanges
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($doc)
        $doc = $null
    }
    if ($null -ne $word) {
        try { $word.Quit(0); $quitOk = $true } catch { Stamp ('quit failed: ' + $_.Exception.Message) }
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($word)
        $word = $null
    }
    [GC]::Collect()
    [GC]::WaitForPendingFinalizers()
    $gone = $true
    if ($null -ne $wordPid) {
        $gone = $false
        for ($k = 0; $k -lt 60; $k++) {
            if ($null -eq (Get-Process -Id $wordPid -ErrorAction SilentlyContinue)) { $gone = $true; break }
            Start-Sleep -Milliseconds 500
        }
    }
    $result.word_pid = $wordPid
    $result.word_quit = $quitOk
    $result.word_process_exited = $gone
    $result.timing = $timing
    $result.total_s = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
    $result.finished = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
    $json = $result | ConvertTo-Json -Depth 6
    [IO.File]::WriteAllText($jsonFull, $json, (New-Object Text.UTF8Encoding($false)))
    Stamp ('json -> ' + $jsonFull + '  (Word quit: ' + $quitOk + ', process exited: ' + $gone + ')')
}
if ($result.ok) { exit 0 } else { exit 1 }
