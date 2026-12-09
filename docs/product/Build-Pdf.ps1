#requires -Version 7.0
<#
.SYNOPSIS
    Builds the product documentation (docs/product/*.md) into handover PDFs.

.DESCRIPTION
    Markdown -> HTML -> PDF, with no package to install. The PDF is build
    output and does not go into git; artifacts/ is ignored.

    Why it is written this way:

    * The HTML step is in this file rather than in a converter off the shelf,
      because the only alternatives on a Windows box are a package nobody has
      installed (pandoc) or a dependency in web/package.json, and this is
      documentation tooling, not part of the application. The subset handled
      here is the subset these two documents use; it is listed in
      ConvertFrom-BlMarkdown.
    * The PDF step drives a Chromium over the DevTools protocol instead of
      plain --print-to-pdf, because page numbers are not reachable any other
      way: Chromium does not implement the CSS @page margin boxes that
      counter(page) needs, and the command line cannot replace the browser's
      own footer, only switch it off. --print-to-pdf remains as a fallback and
      then the pages have no numbers, which the log says out loud.
    * Every browser on the machine is tried, Edge first, and the first one
      that actually leaves a PDF on disk wins. Asking a browser what it is
      does not establish that it works: the machine this was written on has an
      msedge.exe that answers nothing, exits 0, and leaves a headless browser
      running behind it. Printing is the only question worth asking, and
      Stop-BlStrayBrowser clears up after the ones that fail.
    * The version comes from the nearest git tag, or from -Version. A number
      typed into a script is a number that is wrong by the next release.

.PARAMETER Document
    Which markdown files to build. Defaults to overview.md and manual.md next
    to this script. A bare name, a relative path or a full path all work.

.PARAMETER Version
    The version printed on the title page. Default: the nearest git tag, with
    "+N" when the branch is N commits past it.

.PARAMETER OutputDirectory
    Where the PDFs go. Default: artifacts/product-docs under the repository
    root.

.PARAMETER KeepHtml
    Leave the intermediate HTML next to the PDF, for working on the styling.

.EXAMPLE
    pwsh -File docs/product/Build-Pdf.ps1

.EXAMPLE
    pwsh -File docs/product/Build-Pdf.ps1 -Version 1.0.0 -KeepHtml
#>
[CmdletBinding()]
param(
    [string[]] $Document,
    [string]   $Version,
    [string]   $OutputDirectory,
    [switch]   $KeepHtml
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:ProductName = 'BlinkyLite'
$script:ScriptRoot  = $PSScriptRoot
$script:RepoRoot    = (Resolve-Path (Join-Path $PSScriptRoot '..' '..')).Path

# Private use area: markers that cannot occur in the source text, used to park
# code spans and escaped pipes while the rest of the inline markup is rewritten.
$script:MarkOpen  = [char] 0xE000
$script:MarkClose = [char] 0xE001
$script:MarkPipe  = [char] 0xE002

function Resolve-BlVersion {
    [CmdletBinding()]
    param([string] $Explicit)

    if ($Explicit) { return $Explicit }

    Push-Location $script:RepoRoot
    try {
        $tag = & git describe --tags --abbrev=0 2>$null
        if ($LASTEXITCODE -ne 0 -or -not $tag) { return 'unreleased' }
        $tag = $tag.Trim() -replace '^v', ''

        $ahead = & git rev-list --count "v$tag..HEAD" 2>$null
        if ($LASTEXITCODE -eq 0 -and $ahead -and [int] $ahead -gt 0) {
            return "$tag+$ahead"
        }
        return $tag
    } finally {
        Pop-Location
    }
}

function Get-BlBrowserCandidate {
    <#
        Every Chromium on the machine, in the order to try them.

        There is no liveness probe here on purpose. Being on disk does not mean
        a browser works - the machine this was written on has an msedge.exe
        that returns nothing and exit code 0 to everything, --version
        included - and asking it anything is a second thing that can be
        blocked or lie. The only question worth asking is whether a browser
        produces a PDF, so the caller tries each in turn and keeps the first
        one that does.
    #>
    [CmdletBinding()]
    param()

    if ($env:BLINKYLITE_PDF_BROWSER) {
        if (Test-Path -LiteralPath $env:BLINKYLITE_PDF_BROWSER) {
            return @($env:BLINKYLITE_PDF_BROWSER)
        }
        throw "BLINKYLITE_PDF_BROWSER points at nothing: $env:BLINKYLITE_PDF_BROWSER"
    }

    # Edge first: it is on every Windows 11 machine, so a station that can read
    # the documentation can also build it. Chrome next.
    $candidates = @(
        "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe"
        "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
        "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe"
        "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"
        "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe"
        "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
    )
    foreach ($name in 'msedge', 'chrome', 'chromium') {
        $command = Get-Command $name -ErrorAction SilentlyContinue
        if ($command) { $candidates += $command.Source }
    }

    $found = @()
    foreach ($candidate in $candidates) {
        if (-not $candidate -or -not (Test-Path -LiteralPath $candidate)) { continue }
        if ($found -contains $candidate) { continue }
        $found += $candidate
    }

    if ($found.Count -eq 0) {
        throw ('No Edge or Chrome found (looked in Program Files, the local app data ' +
            'directory and PATH). Set BLINKYLITE_PDF_BROWSER to a Chromium browser.')
    }
    return $found
}

function Protect-BlHtml {
    [CmdletBinding()]
    param([string] $Text)

    return $Text.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
}

function ConvertTo-BlInline {
    <#
        Inline markup, in the one order that works: code spans come out first so
        that nothing inside them is treated as markup, then the text is escaped,
        then links, emphasis and strikethrough, and the code spans go back in
        escaped. Doing emphasis before parking the code spans turns
        `a_b_c` into italics.
    #>
    [CmdletBinding()]
    param([string] $Text)

    $codes = [System.Collections.Generic.List[string]]::new()
    $parked = [regex]::Replace($Text, '`([^`]+)`', [System.Text.RegularExpressions.MatchEvaluator] {
        param($m)
        $codes.Add($m.Groups[1].Value)
        return "$script:MarkOpen$($codes.Count - 1)$script:MarkClose"
    })

    $html = Protect-BlHtml $parked

    # Inline images are not used; a screenshot is always a block of its own and
    # is handled there. Links are.
    $html = [regex]::Replace($html, '\[([^\]]*)\]\(([^)\s]+)\)', '<a href="$2">$1</a>')
    $html = [regex]::Replace($html, '\*\*([^*]+)\*\*', '<strong>$1</strong>')
    $html = [regex]::Replace($html, '~~([^~]+)~~', '<s>$1</s>')
    $html = [regex]::Replace($html, '(?<![\w*])\*([^*\n]+)\*(?![\w*])', '<em>$1</em>')

    for ($i = 0; $i -lt $codes.Count; $i++) {
        $html = $html.Replace(
            "$script:MarkOpen$i$script:MarkClose",
            "<code>$(Protect-BlHtml $codes[$i])</code>")
    }

    return $html
}

function Split-BlTableRow {
    [CmdletBinding()]
    param([string] $Line)

    $parked = $Line.Replace('\|', [string] $script:MarkPipe)
    $cells = $parked.Trim().Trim('|') -split '\|'
    return @($cells | ForEach-Object { $_.Trim().Replace([string] $script:MarkPipe, '|') })
}

function ConvertFrom-BlMarkdown {
    <#
        The subset: ATX headings, paragraphs, fenced code blocks (mermaid
        included), pipe tables with an alignment row, unordered and ordered
        lists with continuation lines, block quotes, horizontal rules, and the
        inline markup ConvertTo-BlInline handles. Everything these two
        documents contain, and nothing else - an unsupported construct comes
        out as its own literal text rather than as silence.

        The first level-one heading is returned as the document title instead of
        being written into the body: the title block prints it.
    #>
    [CmdletBinding()]
    param(
        [string] $Markdown,
        # Where a screenshot's relative path is measured from: the folder of the
        # document being converted, not of this script.
        [string] $BaseDirectory = $script:ScriptRoot
    )

    $lines = $Markdown -split "\r?\n"
    $out = [System.Text.StringBuilder]::new()
    $title = $null
    $index = 0

    function Test-BlBlockStart {
        param([string] $Candidate)
        if ($Candidate.Trim() -eq '') { return $true }
        if ($Candidate.StartsWith('```')) { return $true }
        if ($Candidate.StartsWith('|')) { return $true }
        if ($Candidate.StartsWith('> ')) { return $true }
        if ($Candidate.TrimStart().StartsWith('![')) { return $true }
        if ([regex]::IsMatch($Candidate, '^#{1,6}\s')) { return $true }
        if ([regex]::IsMatch($Candidate, '^\s*([-*])\s')) { return $true }
        if ([regex]::IsMatch($Candidate, '^\s*\d+\.\s')) { return $true }
        if ([regex]::IsMatch($Candidate, '^(-{3,}|\*{3,}|_{3,})\s*$')) { return $true }
        return $false
    }

    while ($index -lt $lines.Count) {
        $line = $lines[$index]

        if ($line.Trim() -eq '') { $index++; continue }

        # A screenshot: an image alone on its line, with its alt text used as
        # the caption as well, so the picture says what it is in print too.
        $shot = [regex]::Match($line.Trim(), '^!\[([^\]]*)\]\(([^)\s]+)\)$')
        if ($shot.Success) {
            $alt = $shot.Groups[1].Value
            $relative = $shot.Groups[2].Value
            $imagePath = Join-Path $BaseDirectory $relative
            if (-not (Test-Path -LiteralPath $imagePath)) {
                throw "The document points at a picture that is not there: $relative"
            }
            $extension = [System.IO.Path]::GetExtension($imagePath).ToLowerInvariant()
            $mime = switch ($extension) {
                '.png'  { 'image/png' }
                '.jpg'  { 'image/jpeg' }
                '.jpeg' { 'image/jpeg' }
                '.gif'  { 'image/gif' }
                '.svg'  { 'image/svg+xml' }
                default { throw "Not a kind of picture this build knows: $relative" }
            }
            # Inlined as data rather than linked. The HTML is written next to
            # the PDF and not next to the document, so a relative path would
            # resolve to nothing; and a file:// URL into this checkout would
            # make the printed HTML useless on any other machine.
            $data = [System.Convert]::ToBase64String([System.IO.File]::ReadAllBytes($imagePath))
            [void] $out.AppendLine('<figure class="shot">')
            [void] $out.AppendLine("<img src=""data:$mime;base64,$data"" alt=""$(Protect-BlHtml $alt)"">")
            if ($alt) {
                [void] $out.AppendLine("<figcaption>$(ConvertTo-BlInline $alt)</figcaption>")
            }
            [void] $out.AppendLine('</figure>')
            $index++
            continue
        }

        # Fenced code block.
        if ($line.StartsWith('```')) {
            $language = $line.Substring(3).Trim()
            $index++
            $body = [System.Collections.Generic.List[string]]::new()
            while ($index -lt $lines.Count -and -not $lines[$index].StartsWith('```')) {
                $body.Add($lines[$index])
                $index++
            }
            $index++   # the closing fence
            $text = Protect-BlHtml ($body -join "`n")

            if ($language -eq 'mermaid') {
                # Printed as its source, and it must not pretend to be a
                # picture. Drawing it would mean fetching a diagram library at
                # build time, and a documentation build that needs the internet
                # is one that fails on the wrong day - worse, a script element
                # that cannot be fetched blocks parsing, so the whole document
                # prints as one blank page.
                [void] $out.AppendLine('<figure class="diagram">')
                [void] $out.AppendLine("<pre class=""code diagram-src"">$text</pre>")
                [void] $out.AppendLine('<figcaption>Diagram, as its mermaid source.</figcaption>')
                [void] $out.AppendLine('</figure>')
            } else {
                $class = if ($language) { "code lang-$language" } else { 'code' }
                [void] $out.AppendLine("<pre class=""$class"">$text</pre>")
            }
            continue
        }

        # Heading.
        $heading = [regex]::Match($line, '^(#{1,6})\s+(.*)$')
        if ($heading.Success) {
            $level = $heading.Groups[1].Value.Length
            $text = ConvertTo-BlInline $heading.Groups[2].Value
            if ($level -eq 1 -and -not $title) {
                $title = $text
            } else {
                [void] $out.AppendLine("<h$level>$text</h$level>")
            }
            $index++
            continue
        }

        # Horizontal rule. One that only separates a section from the heading
        # below it would print at the foot of the previous page, where it reads
        # as a mistake - every h2 starts a page of its own already.
        if ([regex]::IsMatch($line, '^(-{3,}|\*{3,}|_{3,})\s*$')) {
            $next = $index + 1
            while ($next -lt $lines.Count -and $lines[$next].Trim() -eq '') { $next++ }
            $followedByHeading = $next -lt $lines.Count -and
                [regex]::IsMatch($lines[$next], '^#{1,3}\s')
            if (-not $followedByHeading) { [void] $out.AppendLine('<hr />') }
            $index++
            continue
        }

        # Pipe table.
        if ($line.StartsWith('|')) {
            $rows = [System.Collections.Generic.List[string]]::new()
            while ($index -lt $lines.Count -and $lines[$index].StartsWith('|')) {
                $rows.Add($lines[$index])
                $index++
            }

            $header = Split-BlTableRow $rows[0]
            $alignments = @()
            $firstBodyRow = 1
            if ($rows.Count -gt 1 -and [regex]::IsMatch($rows[1], '^[\s|:-]+$')) {
                $alignments = @(Split-BlTableRow $rows[1] | ForEach-Object {
                    if ($_.StartsWith(':') -and $_.EndsWith(':')) { 'center' }
                    elseif ($_.EndsWith(':')) { 'right' }
                    else { 'left' }
                })
                $firstBodyRow = 2
            }

            [void] $out.AppendLine('<table>')
            [void] $out.AppendLine('<thead><tr>')
            for ($c = 0; $c -lt $header.Count; $c++) {
                $align = if ($c -lt $alignments.Count) { $alignments[$c] } else { 'left' }
                [void] $out.AppendLine("<th class=""align-$align"">$(ConvertTo-BlInline $header[$c])</th>")
            }
            [void] $out.AppendLine('</tr></thead>')
            [void] $out.AppendLine('<tbody>')
            for ($r = $firstBodyRow; $r -lt $rows.Count; $r++) {
                $cells = Split-BlTableRow $rows[$r]
                [void] $out.AppendLine('<tr>')
                for ($c = 0; $c -lt $cells.Count; $c++) {
                    $align = if ($c -lt $alignments.Count) { $alignments[$c] } else { 'left' }
                    [void] $out.AppendLine("<td class=""align-$align"">$(ConvertTo-BlInline $cells[$c])</td>")
                }
                [void] $out.AppendLine('</tr>')
            }
            [void] $out.AppendLine('</tbody></table>')
            continue
        }

        # Block quote.
        if ($line.StartsWith('> ')) {
            $body = [System.Collections.Generic.List[string]]::new()
            while ($index -lt $lines.Count -and $lines[$index].StartsWith('>')) {
                $body.Add($lines[$index].TrimStart('>').Trim())
                $index++
            }
            [void] $out.AppendLine("<blockquote><p>$(ConvertTo-BlInline ($body -join ' '))</p></blockquote>")
            continue
        }

        # Lists. A continuation line is an indented line that does not start a
        # block of its own; that is how a wrapped bullet stays one bullet.
        $bullet = [regex]::Match($line, '^(\s*)([-*])\s+(.*)$')
        $numbered = [regex]::Match($line, '^(\s*)\d+\.\s+(.*)$')
        if ($bullet.Success -or $numbered.Success) {
            $ordered = $numbered.Success
            $tag = if ($ordered) { 'ol' } else { 'ul' }
            $items = [System.Collections.Generic.List[string]]::new()

            while ($index -lt $lines.Count) {
                $current = $lines[$index]
                $itemMatch = if ($ordered) {
                    [regex]::Match($current, '^(\s*)\d+\.\s+(.*)$')
                } else {
                    [regex]::Match($current, '^(\s*)([-*])\s+(.*)$')
                }
                if (-not $itemMatch.Success) { break }

                $text = $itemMatch.Groups[$itemMatch.Groups.Count - 1].Value
                $index++
                while ($index -lt $lines.Count -and
                       $lines[$index] -match '^\s+\S' -and
                       -not (Test-BlBlockStart $lines[$index].Trim())) {
                    $text += ' ' + $lines[$index].Trim()
                    $index++
                }
                $items.Add("<li>$(ConvertTo-BlInline $text)</li>")
            }

            [void] $out.AppendLine("<$tag>")
            foreach ($item in $items) { [void] $out.AppendLine($item) }
            [void] $out.AppendLine("</$tag>")
            continue
        }

        # Paragraph.
        $body = [System.Collections.Generic.List[string]]::new()
        while ($index -lt $lines.Count -and -not (Test-BlBlockStart $lines[$index])) {
            $body.Add($lines[$index].Trim())
            $index++
        }
        [void] $out.AppendLine("<p>$(ConvertTo-BlInline ($body -join ' '))</p>")
    }

    return [pscustomobject] @{
        Title = $title
        Body  = $out.ToString()
    }
}

function Get-BlStyleSheet {
    [CmdletBinding()]
    param()

    # The accent is D-20's #1DB954, and the colour roles are kept apart the way
    # that decision requires: the green is a fill and a rule, never text on
    # white (2.6:1). Text in the accent colour is the darker #0E7A38 (5.4:1).
    return @'
:root {
    --ink: #1a1a1a;
    --ink-soft: #4a4a4a;
    --rule: #d8d8d8;
    --accent-fill: #1DB954;
    --accent-text: #0E7A38;
    --code-bg: #f6f7f6;
}

@page { size: A4; margin: 18mm 18mm 16mm 18mm; }

html { font-size: 10.5pt; }

body {
    margin: 0;
    color: var(--ink);
    font-family: Cambria, Georgia, "Times New Roman", serif;
    line-height: 1.5;
    -webkit-print-color-adjust: exact;
    print-color-adjust: exact;
}

h1, h2, h3, h4, .title-block__product, .title-block__meta, th {
    font-family: "Segoe UI", Calibri, "Helvetica Neue", Arial, sans-serif;
}

/* A section per page: that is what makes it a document to hand over rather
   than a long scroll with rules in it. */
h2 { break-before: page; page-break-before: always; }
h1, h2, h3, h4 { break-after: avoid; page-break-after: avoid; }

h2 {
    font-size: 15pt;
    font-weight: 600;
    margin: 0 0 0.6em 0;
    padding-bottom: 0.25em;
    border-bottom: 2pt solid var(--accent-fill);
}
h3 { font-size: 12pt; font-weight: 600; margin: 1.4em 0 0.4em 0; }
h4 { font-size: 10.5pt; font-weight: 600; margin: 1.2em 0 0.3em 0; }

p { margin: 0 0 0.65em 0; orphans: 2; widows: 2; }

a { color: var(--accent-text); text-decoration: none; }

strong { font-weight: 600; }

code {
    font-family: Consolas, "Cascadia Mono", "Courier New", monospace;
    font-size: 0.88em;
    background: var(--code-bg);
    padding: 0.05em 0.25em;
    border-radius: 2pt;
}

pre.code {
    font-family: Consolas, "Cascadia Mono", "Courier New", monospace;
    font-size: 8.5pt;
    line-height: 1.35;
    background: var(--code-bg);
    border-left: 2.5pt solid var(--accent-fill);
    padding: 0.6em 0.8em;
    margin: 0 0 0.9em 0;
    /* Long lines wrap instead of being cut off at the page edge. */
    white-space: pre-wrap;
    overflow-wrap: anywhere;
    break-inside: avoid;
    page-break-inside: avoid;
}

figure.diagram { margin: 0 0 1em 0; break-inside: avoid; page-break-inside: avoid; }
figure.diagram figcaption {
    font-size: 8.5pt;
    color: var(--ink-soft);
    font-style: italic;
    margin-top: 0.3em;
}
pre.diagram-src { margin-bottom: 0; }

figure.shot { margin: 0 0 1.1em 0; break-inside: avoid; page-break-inside: avoid; }
figure.shot img {
    /* The console is a wide, dark window. Full text width keeps it legible on
       A4, and the border stops it bleeding into the page on a dark screen. */
    display: block;
    width: 100%;
    height: auto;
    border: 1px solid var(--rule);
    border-radius: 3px;
}
figure.shot figcaption {
    font-size: 8.5pt;
    color: var(--ink-soft);
    font-style: italic;
    margin-top: 0.35em;
}

ul, ol { margin: 0 0 0.7em 0; padding-left: 1.4em; }
li { margin-bottom: 0.3em; }

blockquote {
    margin: 0 0 0.9em 0;
    padding: 0.1em 0 0.1em 0.9em;
    border-left: 2.5pt solid var(--rule);
    color: var(--ink-soft);
}

hr { border: 0; border-top: 1pt solid var(--rule); margin: 1.2em 0; }

table {
    width: 100%;
    border-collapse: collapse;
    font-size: 8.8pt;
    margin: 0 0 1em 0;
    /* A row that splits across a page break is unreadable; a whole table that
       does not fit has to split, so the break is allowed on the table. */
    break-inside: auto;
}
thead { display: table-header-group; }
tr { break-inside: avoid; page-break-inside: avoid; }
th, td {
    border: 0.5pt solid var(--rule);
    padding: 0.35em 0.5em;
    vertical-align: top;
    text-align: left;
}
th { background: #eef4ef; font-weight: 600; font-size: 8.5pt; }
td.align-center, th.align-center { text-align: center; }
td.align-right, th.align-right { text-align: right; }
table code { background: none; padding: 0; }

.title-block { margin: 0 0 1.6em 0; padding-bottom: 0.9em; border-bottom: 3pt solid var(--accent-fill); }
.title-block__product {
    font-size: 11pt;
    font-weight: 600;
    letter-spacing: 0.12em;
    text-transform: uppercase;
    color: var(--accent-text);
    margin: 0 0 0.25em 0;
}
.title-block__title { font-size: 23pt; font-weight: 600; line-height: 1.15; margin: 0 0 0.5em 0; }
.title-block__meta { font-size: 9pt; color: var(--ink-soft); margin: 0; }
'@
}

function New-BlHtmlDocument {
    [CmdletBinding()]
    param(
        [string] $Title,
        [string] $Body,
        [string] $Version
    )

    $built = (Get-Date).ToString('d MMMM yyyy', [cultureinfo]::GetCultureInfo('en-GB'))
    return @"
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<title>$Title</title>
<style>
$(Get-BlStyleSheet)
</style>
</head>
<body>
<header class="title-block">
  <p class="title-block__product">$script:ProductName</p>
  <p class="title-block__title">$Title</p>
  <p class="title-block__meta">Version $Version &nbsp;&middot;&nbsp; $built</p>
</header>
$Body
</body>
</html>
"@
}

function Get-BlPrinterScript {
    <#
        Node, because the footer is the whole reason this is not a one-line
        --print-to-pdf: Page.printToPDF takes a footerTemplate, and the command
        line does not. No packages - fetch and WebSocket are both in the
        runtime.
    #>
    [CmdletBinding()]
    param()

    return @'
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');

const [browser, htmlPath, pdfPath, footerText, settleMsRaw, profileDir] = process.argv.slice(2);
const settleMs = Number(settleMsRaw || 400);

// The caller chooses where the throwaway browser profile goes, because the
// temp directory is not always writable - on a locked-down machine mkdtemp in
// %TEMP% comes back EPERM, and the browser then never starts.
const profile = profileDir || fs.mkdtempSync(path.join(os.tmpdir(), 'blinkylite-pdf-'));
fs.mkdirSync(profile, { recursive: true });
const child = spawn(browser, [
    '--headless=new',
    '--disable-gpu',
    '--no-first-run',
    '--no-default-browser-check',
    '--disable-extensions',
    '--remote-debugging-port=0',
    `--user-data-dir=${profile}`,
    'about:blank',
], { stdio: ['ignore', 'pipe', 'pipe'] });

const fail = (message) => { try { child.kill(); } catch {} console.error(message); process.exit(1); };

let stderr = '';
const endpoint = new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('the browser never printed a DevTools endpoint')), 30000);
    child.stderr.on('data', (chunk) => {
        stderr += chunk.toString();
        const found = stderr.match(/ws:\/\/[^\s]+/);
        if (found) { clearTimeout(timer); resolve(found[0]); }
    });
    child.on('exit', (code) => { clearTimeout(timer); reject(new Error(`the browser exited with ${code}: ${stderr}`)); });
});

const call = (socket, state, method, params, sessionId) => new Promise((resolve, reject) => {
    const id = ++state.id;
    state.pending.set(id, { resolve, reject });
    socket.send(JSON.stringify(sessionId ? { id, method, params, sessionId } : { id, method, params }));
});

(async () => {
    const browserWs = await endpoint;
    const origin = browserWs.replace(/^ws:\/\//, 'http://').replace(/\/devtools\/.*$/, '');

    const socket = new WebSocket(browserWs);
    const state = { id: 0, pending: new Map() };
    socket.addEventListener('message', (event) => {
        const message = JSON.parse(event.data);
        if (message.id && state.pending.has(message.id)) {
            const { resolve, reject } = state.pending.get(message.id);
            state.pending.delete(message.id);
            message.error ? reject(new Error(JSON.stringify(message.error))) : resolve(message.result);
        }
    });
    await new Promise((resolve, reject) => {
        socket.addEventListener('open', resolve, { once: true });
        socket.addEventListener('error', () => reject(new Error('could not reach the DevTools endpoint')), { once: true });
    });

    const fileUrl = 'file:///' + htmlPath.replace(/\\/g, '/').replace(/^\//, '');
    const { targetId } = await call(socket, state, 'Target.createTarget', { url: fileUrl });
    const { sessionId } = await call(socket, state, 'Target.attachToTarget', { targetId, flatten: true });

    await call(socket, state, 'Page.enable', {}, sessionId);
    await call(socket, state, 'Runtime.enable', {}, sessionId);

    // Ask the page what state it is in, rather than waiting for the load
    // event. The event is not enough on its own - web fonts settle after it
    // and text reflows when they do - and it can also be missed outright,
    // because the target is created with its URL and can finish loading
    // before Page.enable arrives.
    const readiness = `(async () => {
        if (document.readyState !== 'complete') { return 'still parsing'; }
        await document.fonts.ready;
        const waiting = Array.from(document.images)
            .filter((image) => !image.complete || image.naturalWidth === 0);
        return waiting.length ? ('pictures not decoded: ' + waiting.length) : 'ready';
    })()`;
    const deadline = Date.now() + 20000;
    let readyState = 'never asked';
    while (Date.now() < deadline) {
        const answer = await call(socket, state, 'Runtime.evaluate',
            { expression: readiness, awaitPromise: true, returnByValue: true }, sessionId);
        readyState = answer.result && answer.result.value;
        if (readyState === 'ready') { break; }
        await new Promise((again) => setTimeout(again, 100));
    }
    if (readyState !== 'ready') {
        throw new Error('the page was not ready to print after 20s - ' + readyState);
    }
    // Laying the page out once the fonts have landed still takes a frame.
    await new Promise((r) => setTimeout(r, settleMs));

    // The page number has to sit in ONE flex item: as three children of a
    // space-between row, "1", "/" and "12" end up spread across the footer.
    const footer = `<div style="width:100%;font:7.5pt 'Segoe UI',Arial,sans-serif;color:#4a4a4a;
        padding:0 18mm;display:flex;justify-content:space-between;align-items:baseline;">
        <span>${footerText}</span>
        <span><span class="pageNumber"></span> of <span class="totalPages"></span></span></div>`;

    const { data } = await call(socket, state, 'Page.printToPDF', {
        printBackground: true,
        paperWidth: 8.27,
        paperHeight: 11.69,
        marginTop: 0.55,
        marginBottom: 0.55,
        marginLeft: 0.71,
        marginRight: 0.71,
        displayHeaderFooter: true,
        headerTemplate: '<div></div>',
        footerTemplate: footer,
        preferCSSPageSize: false,
    }, sessionId);

    fs.writeFileSync(pdfPath, Buffer.from(data, 'base64'));
    socket.close();
    child.kill();
    fs.rmSync(profile, { recursive: true, force: true });
    console.log('ok');
})().catch((error) => fail(error.message));
'@
}

function Stop-BlStrayBrowser {
    <#
        Kills any browser still running with the throwaway profile of the
        attempt that just ended.

        This is not tidiness. A headless browser that cannot print may not
        fail either: the msedge on the machine this was written on returns
        immediately with exit code 0, having detached a browser that then runs
        for ever. Eighty-two of them were found after an afternoon of builds.
        Matching on the profile path is what makes this safe - it is unique to
        one attempt of one run, so a browser the user has open is never a
        candidate.
    #>
    [CmdletBinding()]
    param([string] $ProfilePath)

    $killed = 0
    try {
        $strays = Get-CimInstance Win32_Process -Filter "Name='msedge.exe' OR Name='chrome.exe'" -ErrorAction Stop |
            Where-Object { $_.CommandLine -and $_.CommandLine.Contains($ProfilePath) }
        foreach ($stray in $strays) {
            try { Stop-Process -Id $stray.ProcessId -Force -ErrorAction Stop; $killed++ } catch { }
        }
    } catch {
        Write-Verbose "Could not look for stray browsers: $($_.Exception.Message)"
    }

    # Windows releases the handles a moment after the process goes, so the
    # directory is still busy if it is deleted in the same breath.
    if ($killed -gt 0) { Start-Sleep -Milliseconds 400 }

    foreach ($attempt in 1..3) {
        if (-not (Test-Path -LiteralPath $ProfilePath)) { return }
        Remove-Item -LiteralPath $ProfilePath -Recurse -Force -ErrorAction SilentlyContinue
        if (-not (Test-Path -LiteralPath $ProfilePath)) { return }
        Start-Sleep -Milliseconds 300
    }
    Write-Verbose "Left a browser profile behind in the temp directory: $ProfilePath"
}

function Invoke-BlPdfPrint {
    <#
        Tries each browser, and for each one the DevTools route before the
        plain --print-to-pdf route, and keeps the first combination that leaves
        a PDF on disk. Returns which browser and which route, because "it
        printed" and "it printed with page numbers" are different outcomes and
        the caller has to be able to say which happened.
    #>
    [CmdletBinding()]
    param(
        [string]   $HtmlPath,
        [string]   $PdfPath,
        [string[]] $Browser,
        [string]   $FooterText,
        [int]      $SettleMs,
        [string]   $WorkDirectory
    )

    # The throwaway profile goes under the temp directory and not next to the
    # output, because Chrome refuses a profile inside the repository working
    # tree: it exits 21 and prints nothing. Every attempt gets a directory of
    # its own, because 21 is also what Chrome says when it cannot lock a
    # profile another browser process is still holding - and the attempt
    # before this one may have left one behind.
    $profileRoot = Join-Path ([System.IO.Path]::GetTempPath()) "blinkylite-pdf-$PID"
    $attempt = 0
    $printer = Join-Path $WorkDirectory 'print-to-pdf.cjs'
    $node = Get-Command node -ErrorAction SilentlyContinue
    if (-not $node) {
        Write-Warning 'Node was not found, so the pages will have no numbers.'
    }
    $problems = [System.Collections.Generic.List[string]]::new()

    try {
        foreach ($exe in $Browser) {
            $name = [System.IO.Path]::GetFileNameWithoutExtension($exe)

            if ($node) {
                $profile = "$profileRoot-$([string](++$attempt))"
                try {
                    Set-Content -LiteralPath $printer -Value (Get-BlPrinterScript) -Encoding utf8
                    $output = & $node.Source $printer $exe $HtmlPath $PdfPath `
                        $FooterText $SettleMs $profile 2>&1
                    if (Test-Path -LiteralPath $PdfPath) {
                        return [pscustomobject] @{ Browser = $name; Route = 'DevTools, with page numbers' }
                    }
                    $problems.Add("$name/DevTools: $(($output -join ' ').Trim())")
                } catch {
                    $problems.Add("$name/DevTools: $($_.Exception.Message)")
                } finally {
                    Stop-BlStrayBrowser -ProfilePath $profile
                }
            }

            # Its own profile directory, so a browser the user has open is left
            # alone. No footer on this route, therefore no page numbers.
            $profile = "$profileRoot-$([string](++$attempt))"
            $arguments = @(
                '--headless=new'
                '--disable-gpu'
                '--no-first-run'
                '--no-default-browser-check'
                '--no-pdf-header-footer'
                "--user-data-dir=$profile"
                "--print-to-pdf=$PdfPath"
                ('file:///' + ($HtmlPath -replace '\\', '/'))
            )
            try {
                & $exe @arguments 2>&1 | Out-Null
                if (Test-Path -LiteralPath $PdfPath) {
                    return [pscustomobject] @{ Browser = $name; Route = 'print-to-pdf, NO page numbers' }
                }
                $problems.Add("$name/print-to-pdf: produced no file")
            } catch {
                $problems.Add("$name/print-to-pdf: $($_.Exception.Message)")
            } finally {
                Stop-BlStrayBrowser -ProfilePath $profile
            }
        }
    } finally {
        Remove-Item -LiteralPath $printer -Force -ErrorAction SilentlyContinue
    }

    throw ("No browser produced a PDF for $HtmlPath. Tried:`n  " + ($problems -join "`n  "))
}

function Get-BlPageCount {
    [CmdletBinding()]
    param([string] $PdfPath)

    # Enough PDF to count pages without a library: the page tree's root says
    # how many there are. Latin-1 keeps one byte one character.
    $text = [System.IO.File]::ReadAllText($PdfPath, [System.Text.Encoding]::Latin1)
    $counts = [regex]::Matches($text, '/Type\s*/Pages\b[^>]*?/Count\s+(\d+)') |
        ForEach-Object { [int] $_.Groups[1].Value }
    if ($counts) { return [int] ($counts | Measure-Object -Maximum).Maximum }

    $pages = ([regex]::Matches($text, '/Type\s*/Page[^s]')).Count
    if ($pages -gt 0) { return [int] $pages }
    return 0
}

# ---------------------------------------------------------------------------

if (-not $Document -or $Document.Count -eq 0) {
    $Document = @('overview.md', 'manual.md')
}
if (-not $OutputDirectory) {
    $OutputDirectory = Join-Path $script:RepoRoot 'artifacts' 'product-docs'
}

$resolvedVersion = Resolve-BlVersion -Explicit $Version
$browsers = Get-BlBrowserCandidate
$null = New-Item -ItemType Directory -Path $OutputDirectory -Force
# Made absolute before anything builds a path from it. The printer turns the
# HTML's path into a file:// URL, and a relative one ("artifacts") becomes
# file:///artifacts/manual.html, which on Windows is C:\artifacts\manual.html -
# a file that does not exist. Chrome then prints its own "file not found" page
# without an error, and the build cheerfully reports a one-page PDF.
$OutputDirectory = (Resolve-Path -LiteralPath $OutputDirectory).Path

Write-Host "BlinkyLite product documentation -> PDF"
Write-Host "  browsers: $(($browsers | ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_) }) -join ', ') (first that prints wins)"
Write-Host "  version : $resolvedVersion"
Write-Host "  output  : $OutputDirectory"
Write-Host ''

$results = [System.Collections.Generic.List[object]]::new()

foreach ($name in $Document) {
    $source = if (Test-Path -LiteralPath $name) {
        (Resolve-Path -LiteralPath $name).Path
    } else {
        $candidate = Join-Path $script:ScriptRoot $name
        # Takes "overview" as readily as "overview.md": the name in the table
        # of contents is the stem, and that is what people type.
        if (-not (Test-Path -LiteralPath $candidate) -and -not [System.IO.Path]::GetExtension($name)) {
            $candidate = Join-Path $script:ScriptRoot "$name.md"
        }
        if (-not (Test-Path -LiteralPath $candidate)) { throw "No such document: $name" }
        (Resolve-Path -LiteralPath $candidate).Path
    }

    $stem = [System.IO.Path]::GetFileNameWithoutExtension($source)
    $markdown = Get-Content -LiteralPath $source -Raw -Encoding utf8
    $converted = ConvertFrom-BlMarkdown -Markdown $markdown `
        -BaseDirectory ([System.IO.Path]::GetDirectoryName($source))
    $title = if ($converted.Title) { $converted.Title } else { $stem }

    # The title block prints the product name itself, so a title that already
    # carries it would say it twice.
    $plainTitle = ([regex]::Replace($title, '<[^>]+>', '')).Trim()
    $shortTitle = ([regex]::Replace($plainTitle, "^$script:ProductName\s*[-–—:]\s*", '')).Trim()
    if (-not $shortTitle) { $shortTitle = $plainTitle }
    $shortTitle = $shortTitle.Substring(0, 1).ToUpperInvariant() + $shortTitle.Substring(1)

    $html = New-BlHtmlDocument -Title $shortTitle -Body $converted.Body `
        -Version $resolvedVersion
    $htmlPath = Join-Path $OutputDirectory "$stem.html"
    Set-Content -LiteralPath $htmlPath -Value $html -Encoding utf8

    $pdfPath = Join-Path $OutputDirectory "blinkylite-$stem-$resolvedVersion.pdf"
    if (Test-Path -LiteralPath $pdfPath) { Remove-Item -LiteralPath $pdfPath -Force }

    $footer = "$script:ProductName $shortTitle &middot; version $resolvedVersion"
    $how = Invoke-BlPdfPrint -HtmlPath $htmlPath -PdfPath $pdfPath -Browser $browsers `
        -FooterText $footer -SettleMs 400 -WorkDirectory $OutputDirectory

    # Checked before the HTML is thrown away, because the HTML is the only
    # thing that says what the browser was asked to print.
    $pages = Get-BlPageCount -PdfPath $pdfPath
    $sections = ([regex]::Matches($converted.Body, '<h2[\s>]')).Count
    if ($pages -lt $sections) {
        throw (
            "$stem.md came back as $pages page(s). It has $sections sections and " +
            "each one starts a page, so the browser printed something other than " +
            "this document - most often its own error page, when the HTML's path " +
            "did not resolve. The HTML has been kept at $htmlPath; open it and see " +
            "what it shows.")
    }

    if (-not $KeepHtml) { Remove-Item -LiteralPath $htmlPath -Force }

    $file = Get-Item -LiteralPath $pdfPath
    $results.Add([pscustomobject] @{
        Document = "$stem.md"
        Pdf      = $file.Name
        KiB      = [int] [math]::Round($file.Length / 1KB)
        Pages    = $pages
        Browser  = $how.Browser
        Route    = $how.Route
    })
}

$results | Format-Table -AutoSize
Write-Host "Done. The PDFs are build output and stay out of git (artifacts/ is ignored)."

# The browsers this script drives exit non-zero even when they printed what
# was asked of them - headless Chrome does it after being told to close, and
# the Edge that never prints here leaves its own code behind. That code
# outlives the script in $LASTEXITCODE, and a pwsh step in GitHub Actions ends
# with "exit $LASTEXITCODE", so a release would fail with both finished PDFs
# sitting on disk. Everything that can go wrong above throws; reaching this
# line means the documents are built.
$global:LASTEXITCODE = 0
