$ErrorActionPreference = 'Stop'

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot '..')

function Assert-PathExists {
    param(
        [string]$RelativePath,
        [string]$Kind
    )

    $fullPath = Join-Path $repoRoot $RelativePath
    if (-not (Test-Path -LiteralPath $fullPath -PathType $Kind)) {
        throw "Missing required ${Kind}: $RelativePath"
    }
}

function Assert-TextContains {
    param(
        [string]$RelativePath,
        [string[]]$Patterns
    )

    $fullPath = Join-Path $repoRoot $RelativePath
    $content = Get-Content -LiteralPath $fullPath -Raw -Encoding utf8

    foreach ($pattern in $Patterns) {
        if ($content -notmatch [regex]::Escape($pattern)) {
            throw "Expected '$RelativePath' to contain '$pattern'"
        }
    }
}

Write-Host '[repo-checks] Verifying required directories...'
foreach ($dir in @(
    '.cursor',
    '.cursor/rules',
    '.vscode',
    'docs',
    'src',
    'src/client',
    'src/server',
    'src/shared',
    'tests'
)) {
    Assert-PathExists -RelativePath $dir -Kind Container
}

Write-Host '[repo-checks] Verifying required files...'
foreach ($file in @(
    '.editorconfig',
    '.gitignore',
    '.stylua.toml',
    'default.project.json',
    'mise.toml',
    'README.md',
    'selene.toml',
    'wally.toml',
    'docs/dev-workflow.md',
    'docs/repo-structure.md',
    'docs/task-contract.md',
    'docs/pr-template.md',
    'docs/review-checklist.md',
    'tests/run-repo-checks.ps1'
)) {
    Assert-PathExists -RelativePath $file -Kind Leaf
}

Write-Host '[repo-checks] Verifying git initialization...'
Assert-PathExists -RelativePath '.git' -Kind Container

Write-Host '[repo-checks] Verifying workflow commands...'
Assert-TextContains -RelativePath 'mise.toml' -Patterns @(
    '[tasks.install]',
    '[tasks.serve]',
    '[tasks.sourcemap]',
    '[tasks.format]',
    '[tasks.lint]',
    '[tasks.test]'
)

Write-Host '[repo-checks] Verifying ignored local artifacts...'
Assert-TextContains -RelativePath '.gitignore' -Patterns @(
    'Packages/',
    'sourcemap.json',
    'mise/',
    'HCLW.zip'
)

Write-Host '[repo-checks] Verifying docs reference the W0 command loop...'
Assert-TextContains -RelativePath 'README.md' -Patterns @(
    'mise run format',
    'mise run lint',
    'mise run test'
)
Assert-TextContains -RelativePath 'docs/dev-workflow.md' -Patterns @(
    'mise run format',
    'mise run lint',
    'mise run test'
)

Write-Host '[repo-checks] Repo OS checks passed.'
