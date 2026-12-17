Describe 'sync-to-repo removes a pre-rename overlay (Hub #573)' {
    It 'removes engineering-speckit.yml and keeps workflow-gates-speckit.yml' {
        $repo = Join-Path $PSScriptRoot '..\..'
        $tgt = Join-Path ([IO.Path]::GetTempPath()) "so-$([guid]::NewGuid().ToString('N').Substring(0,8))"
        New-Item -ItemType Directory -Force "$tgt/.specify/extensions", "$tgt/.specify/workflows/speckit", "$tgt/.specify/workflows/overlays/speckit" | Out-Null
        "workflow:`n  id: speckit" | Set-Content "$tgt/.specify/workflows/speckit/workflow.yml"
        'old' | Set-Content "$tgt/.specify/workflows/overlays/speckit/engineering-speckit.yml"
        pwsh -NoProfile -File (Join-Path $repo 'scripts/sync-to-repo.ps1') -Target $tgt -AllowUncommitted 2>$null | Out-Null
        Test-Path "$tgt/.specify/workflows/overlays/speckit/engineering-speckit.yml" | Should -BeFalse
        Test-Path "$tgt/.specify/workflows/overlays/speckit/workflow-gates-speckit.yml" | Should -BeTrue
        Remove-Item $tgt -Recurse -Force
    }
}

Describe 'sync-to-repo migrates an old adopter to the new names' {
    BeforeAll {
        $script:syncRepo = Join-Path $PSScriptRoot '..\..'
        function New-OldAdopter {
            $t = Join-Path ([IO.Path]::GetTempPath()) "mig-$([guid]::NewGuid().ToString('N').Substring(0,8))"
            foreach ($d in '.specify/extensions/engineering-checks/scripts', '.specify/extensions/common/scripts', '.specify/memory', '.specify/adopt', '.specify/workflows/speckit', '.specify/workflows/nkda-refine', '.specify/workflows/overlays/speckit', '.agent/skills/speckit-engineering-checks-wkr', '.agent/skills/speckit-common-ask-operator', '.agent/skills/my-own-skill', '.agent/skills/speckit-plan') { New-Item -ItemType Directory -Force "$t/$d" | Out-Null }
            '{"hooks":{"PreToolUse":[{"matcher":"*","hooks":[{"type":"command","command":"python3 .specify/events.py speckit.engineering-checks.guard pre_tool_use 30","timeout":35,"__speckit_event__":true}]}]},"permissions":{"allow":["Skill(speckit-engineering-checks-wkr)","PowerShell(*.specify/extensions/common/scripts/approval-check.ps1*)"]}}' | Set-Content "$t/.agent/settings.json"
            $cfg = Get-Content (Join-Path $script:syncRepo 'extensions/workflow-gates/workflow/workflow.default.json') -Raw | ConvertFrom-Json -AsHashtable
            $cfg.e2eProof = 'pwsh -File .specify/extensions/engineering-checks/scripts/run-proof.ps1'
            $cfg | ConvertTo-Json -Depth 20 | Set-Content "$t/.specify/memory/workflow.json"
            '& .specify/extensions/common/scripts/approval-check.ps1' | Set-Content "$t/.specify/memory/proof.ps1"
            "workflow:`n  id: speckit" | Set-Content "$t/.specify/workflows/speckit/workflow.yml"
            "workflow:`n  id: nkda-refine" | Set-Content "$t/.specify/workflows/nkda-refine/workflow.yml"
            '# runs nkda-adopt then speckit.engineering-checks.wkr' | Set-Content "$t/.specify/adopt/carry.ps1"
            'old' | Set-Content "$t/.specify/workflows/overlays/speckit/engineering-speckit.yml"
            'old' | Set-Content "$t/.agent/skills/speckit-engineering-checks-wkr/SKILL.md"
            'old' | Set-Content "$t/.agent/skills/speckit-common-ask-operator/SKILL.md"
            'mine' | Set-Content "$t/.agent/skills/my-own-skill/SKILL.md"
            'stock' | Set-Content "$t/.agent/skills/speckit-plan/SKILL.md"
            $t
        }
    }
    It 'rewrites the old ids, removes the old folders, skills and overlays, and prints each change' {
        $t = New-OldAdopter
        $out = pwsh -NoProfile -File (Join-Path $script:syncRepo 'scripts/sync-to-repo.ps1') -Target $t -AllowUncommitted 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 0 -Because $out
        $out | Should -Match 'migrated \.agent[\\/]settings\.json to the new names'
        $out | Should -Match 'removed \.specify[\\/]extensions[\\/]engineering-checks \(pre-rename name\)'
        $s = Get-Content "$t/.agent/settings.json" -Raw
        $s | Should -Match 'speckit\.workflow-gates\.guard'
        $s | Should -Match 'Skill\(speckit-workflow-gates-worker\)'
        $s | Should -Match 'extensions/agent-evidence/scripts/approval-check\.ps1'
        Get-Content "$t/.specify/memory/workflow.json" -Raw | Should -Match 'extensions/workflow-gates/scripts/run-proof\.ps1'
        Get-Content "$t/.specify/memory/proof.ps1" -Raw | Should -Match 'extensions/agent-evidence/'
        (Get-Content "$t/.specify/adopt/carry.ps1" -Raw).Trim() | Should -Be '# runs adopt-workflow-gates then speckit.workflow-gates.worker'
        foreach ($gone in '.specify/extensions/engineering-checks', '.specify/extensions/common', '.specify/workflows/nkda-refine', '.agent/skills/speckit-engineering-checks-wkr', '.agent/skills/speckit-common-ask-operator', '.specify/workflows/overlays/speckit/engineering-speckit.yml') { Test-Path "$t/$gone" | Should -BeFalse -Because $gone }
        Test-Path "$t/.agent/skills/my-own-skill/SKILL.md" | Should -BeTrue
        foreach ($sk in 'speckit-workflow-gates-worker', 'speckit-workflow-gates-manager') { Test-Path "$t/.agent/skills/$sk/SKILL.md" | Should -BeTrue -Because $sk }
        Test-Path "$t/.specify/extensions/workflow-gates" | Should -BeTrue
        Remove-Item $t -Recurse -Force
    }
    It 'fails with the list, changing nothing, when an old id would be left in the repo''s own rule files' {
        $t = New-OldAdopter
        'Run speckit.engineering-checks.wkr for each item.' | Set-Content "$t/AGENTS.md"
        $out = pwsh -NoProfile -File (Join-Path $script:syncRepo 'scripts/sync-to-repo.ps1') -Target $t -AllowUncommitted 2>&1 | Out-String
        $LASTEXITCODE | Should -Be 1
        $out | Should -Match 'AGENTS\.md:1'
        Test-Path "$t/.specify/extensions/engineering-checks" | Should -BeTrue
        Get-Content "$t/.agent/settings.json" -Raw | Should -Match 'speckit\.engineering-checks\.guard'
        Remove-Item $t -Recurse -Force
    }
}
