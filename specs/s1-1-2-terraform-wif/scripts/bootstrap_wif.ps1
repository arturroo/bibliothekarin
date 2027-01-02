<#
.SYNOPSIS
    One-time idempotent GCP WIF, Service Account, State Bucket & GitHub Actions bootstrap
    for Story 1.1.2 (bibliothekarin).

.DESCRIPTION
    Provisions inside the target GCP project (100% self-contained, zero static SA JSON keys):
      1. Prerequisite bootstrap APIs
      2. Dedicated versioned GCS state bucket (EUROPE-WEST6, UBLA + PAP enforced + versioning)
      3. Project-local Workload Identity Pool & GitHub OIDC Provider (strict CEL condition
         matching repository, owner ID, repo ID, and job_workflow_ref for terraform.yml +
         guarded attribute.repo_ref_env mapping)
      4. Dual Service Accounts (strict Story 1.1.2 least privilege — zero self-escalation):
           - sa-gha-tf-plan  (RO: viewer + iam.securityReviewer + storage.objectViewer)
           - sa-gha-tf-apply (RW: viewer + serviceUsageAdmin + storage.objectUser)
      5. GitHub Environment 'gcp-apply' restricted strictly to branch 'main'
         (preserving any existing reviewers/wait timers on re-run)
      6. Seven GitHub Actions Repository Secrets piped via stdin (never passed on argv)

    Designed for Windows PowerShell 5.1. Safe to re-run (idempotent).
#>
[CmdletBinding()]
param(
    [ValidatePattern('^[a-z][a-z0-9-]{4,28}[a-z0-9]$')]
    [string]$ProjectId        = "bibliothekarin",

    [ValidatePattern('^[0-9]{6,20}$')]
    [string]$ProjectNumber    = "272209271457",

    [ValidatePattern('^[a-z]+-[a-z]+[0-9]+$')]
    [string]$Region           = "europe-west6",

    [ValidatePattern('^[a-z0-9][a-z0-9._-]{1,61}[a-z0-9]$')]
    [string]$StateBucket      = "af-bibliothekarin-tfstate",

    [ValidatePattern('^[a-zA-Z0-9._/-]+$')]
    [string]$StatePrefix      = "terraform/state",

    [ValidatePattern('^[a-z][a-z0-9-]{2,30}[a-z0-9]$')]
    [string]$WifPoolId        = "wif-pool-github",

    [ValidatePattern('^[a-z][a-z0-9-]{2,30}[a-z0-9]$')]
    [string]$WifProviderId    = "wif-prov-github",

    [ValidatePattern('^[a-z][a-z0-9-]{4,28}[a-z0-9]$')]
    [string]$PlanSaId         = "sa-gha-tf-plan",

    [ValidatePattern('^[a-z][a-z0-9-]{4,28}[a-z0-9]$')]
    [string]$ApplySaId        = "sa-gha-tf-apply",

    [ValidatePattern('^[a-zA-Z0-9._-]+$')]
    [string]$GitHubEnvName    = "gcp-apply",

    [ValidatePattern('^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$')]
    [string]$GitHubRepo       = "arturroo/bibliothekarin",

    [ValidatePattern('^[0-9]+$')]
    [string]$GitHubOwnerId    = "4991895",

    [ValidatePattern('^[0-9]+$')]
    [string]$GitHubRepoId     = "1074191812"
)

$ErrorActionPreference = "Stop"

# Strictly enforce GitHub's official OIDC issuer (prevent untrusted issuer redirection).
$GitHubOidcIssuer = "https://token.actions.githubusercontent.com"
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$TempFiles = New-Object System.Collections.Generic.List[string]

function Write-TempUtf8NoBom {
    param(
        [Parameter(Mandatory = $true)][string]$Content,
        [Parameter(Mandatory = $true)][string]$Extension
    )
    $path = Join-Path ([System.IO.Path]::GetTempPath()) ("biblio-bootstrap-" + [System.Guid]::NewGuid().ToString("N") + $Extension)
    [System.IO.File]::WriteAllText($path, $Content, $Utf8NoBom)
    $TempFiles.Add($path) | Out-Null
    return $path
}

function Invoke-External {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [switch]$AllowFailure,
        [string]$ActionDescription = "",
        [string]$ErrorHint = ""
    )
    $previousEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $stdoutLines = New-Object System.Collections.Generic.List[string]
    $stderrLines = New-Object System.Collections.Generic.List[string]
    try {
        & $FilePath @Arguments 2>&1 | ForEach-Object {
            if ($_ -is [System.Management.Automation.ErrorRecord]) {
                $stderrLines.Add($_.ToString()) | Out-Null
            }
            else {
                $stdoutLines.Add($_.ToString()) | Out-Null
            }
        }
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousEap
    }

    $stdoutText = ($stdoutLines -join [Environment]::NewLine).Trim()
    $stderrText = ($stderrLines -join [Environment]::NewLine).Trim()
    $combinedText = ((@($stdoutText, $stderrText) | Where-Object { $_ -ne "" }) -join [Environment]::NewLine).Trim()

    $result = [PSCustomObject]@{
        ExitCode = $exitCode
        StdOut   = $stdoutText
        StdErr   = $stderrText
        Output   = $combinedText
    }

    if (-not $AllowFailure -and $exitCode -ne 0) {
        # Never dump raw argv in fallback error messages (prevents leaking sensitive values).
        $label = if ($ActionDescription) { $ActionDescription } else { "$FilePath command" }
        $hint = if ($ErrorHint) { $ErrorHint } else { "Inspect gcloud/gh authentication, active permissions, and the command output above, then re-run this script." }
        throw @"
ACTIONABLE ERROR: Step failed -> $label (exit code $exitCode)
Details: $($result.Output)
Where to inspect: Verify active 'gcloud auth list' / 'gh auth status' and IAM roles on project '$ProjectId'.
Next step: $hint
"@
    }

    return $result
}

function Set-GitHubSecretFromStdin {
    param(
        [Parameter(Mandatory = $true)][string]$SecretName,
        [Parameter(Mandatory = $true)][string]$SecretValue,
        [Parameter(Mandatory = $true)][string]$Repo
    )
    $ghCmd = Get-Command "gh" -ErrorAction Stop
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $ghCmd.Source
    $psi.Arguments = "secret set $SecretName --repo $Repo"
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    try {
        [void]$proc.Start()
        # Write exact UTF-8 bytes without BOM or trailing CR/LF (zero argv exposure).
        $bytes = $Utf8NoBom.GetBytes($SecretValue.Trim())
        $proc.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $proc.StandardInput.BaseStream.Flush()
        $proc.StandardInput.Close()
        $stderr = $proc.StandardError.ReadToEnd().Trim()
        $proc.WaitForExit()
        if ($proc.ExitCode -ne 0) {
            throw @"
ACTIONABLE ERROR: Failed to set GitHub Actions secret '$SecretName' (exit code $($proc.ExitCode)).
Details: $stderr
Where to inspect: Run 'gh auth status' and verify 'repo' scope for $Repo.
Next step: Re-authenticate via 'gh auth login' if needed and re-run bootstrap_wif.ps1.
"@
        }
    }
    finally {
        $proc.Dispose()
    }
}

function Ensure-ProjectIamBinding {
    param(
        [Parameter(Mandatory = $true)][string]$MemberEmail,
        [Parameter(Mandatory = $true)][string]$Role
    )
    Invoke-External -FilePath "gcloud" -Arguments @(
        "projects", "add-iam-policy-binding", $ProjectId,
        "--member=serviceAccount:$MemberEmail",
        "--role=$Role",
        "--condition=None",
        "--quiet"
    ) -ActionDescription "Bind $Role on project $ProjectId to $MemberEmail" `
      -ErrorHint "Ensure your active gcloud identity holds roles/resourcemanager.projectIamAdmin or roles/owner on '$ProjectId'." | Out-Null
}

function Ensure-BucketIamBinding {
    param(
        [Parameter(Mandatory = $true)][string]$BucketName,
        [Parameter(Mandatory = $true)][string]$MemberEmail,
        [Parameter(Mandatory = $true)][string]$Role
    )
    Invoke-External -FilePath "gcloud" -Arguments @(
        "storage", "buckets", "add-iam-policy-binding", "gs://$BucketName",
        "--member=serviceAccount:$MemberEmail",
        "--role=$Role",
        "--condition=None",
        "--quiet"
    ) -ActionDescription "Bind $Role on gs://$BucketName to $MemberEmail" `
      -ErrorHint "Ensure your active gcloud identity holds roles/storage.admin or roles/owner on '$ProjectId'." | Out-Null
}

function Ensure-ServiceAccount {
    param(
        [Parameter(Mandatory = $true)][string]$AccountId,
        [Parameter(Mandatory = $true)][string]$DisplayName,
        [Parameter(Mandatory = $true)][string]$Description
    )
    $email = "$AccountId@$ProjectId.iam.gserviceaccount.com"
    $check = Invoke-External -FilePath "gcloud" -Arguments @(
        "iam", "service-accounts", "describe", $email,
        "--project=$ProjectId",
        "--format=value(email)"
    ) -AllowFailure

    if ($check.ExitCode -ne 0) {
        if ($check.Output -match "NOT_FOUND|not found|Unknown service account|404") {
            Write-Host "Creating Service Account $email ..."
            Invoke-External -FilePath "gcloud" -Arguments @(
                "iam", "service-accounts", "create", $AccountId,
                "--project=$ProjectId",
                "--display-name=$DisplayName",
                "--description=$Description"
            ) -ActionDescription "Create Service Account $AccountId" `
              -ErrorHint "Ensure roles/iam.serviceAccountAdmin is granted and iam.googleapis.com is enabled." | Out-Null
        }
        else {
            throw "ACTIONABLE ERROR: Failed to describe Service Account '$email'. Output: $($check.Output). Inspect gcloud auth/IAM and re-run."
        }
    }
    else {
        Write-Host "Service Account $email already exists (skipping create)."
    }

    return $email
}

try {
    Write-Host "=== Pre-flight Tool & Identity Checks ==="
    foreach ($tool in @("gcloud", "gh")) {
        if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
            throw "ACTIONABLE ERROR: Required CLI '$tool' was not found in PATH. Install '$tool', sign in, and re-run bootstrap_wif.ps1."
        }
    }

    $ghCheck = Invoke-External -FilePath "gh" -Arguments @("auth", "status") -AllowFailure
    if ($ghCheck.ExitCode -ne 0) {
        throw "ACTIONABLE ERROR: GitHub CLI is not authenticated. Run 'gh auth login' (with 'repo' scope) and re-run bootstrap_wif.ps1."
    }

    $projNumCheck = Invoke-External -FilePath "gcloud" -Arguments @(
        "projects", "describe", $ProjectId,
        "--format=value(projectNumber)"
    ) -ActionDescription "Verify GCP project $ProjectId number" `
      -ErrorHint "Check 'gcloud auth list' and ensure your active identity can describe project '$ProjectId'."

    if ($projNumCheck.StdOut -ne $ProjectNumber) {
        throw @"
ACTIONABLE ERROR: ProjectNumber mismatch for '$ProjectId'.
Expected parameter: $ProjectNumber
Live GCP returned:  $($projNumCheck.StdOut)
Where to inspect: Verify -ProjectId / -ProjectNumber parameters against 'gcloud projects describe $ProjectId'.
Next step: Re-run bootstrap_wif.ps1 with the matching -ProjectNumber.
"@
    }

    Write-Host "=== 1. Enable Bootstrap Prerequisite APIs on $ProjectId ==="
    $bootstrapApis = @(
        "cloudresourcemanager.googleapis.com",
        "iam.googleapis.com",
        "iamcredentials.googleapis.com",
        "serviceusage.googleapis.com",
        "storage.googleapis.com",
        "sts.googleapis.com"
    )
    Invoke-External -FilePath "gcloud" -Arguments (@("services", "enable") + $bootstrapApis + @("--project=$ProjectId")) `
        -ActionDescription "Enable bootstrap APIs on $ProjectId" `
        -ErrorHint "Verify billing is linked and your active account holds roles/serviceusage.serviceUsageAdmin or roles/owner." | Out-Null

    Write-Host "=== 2. Ensure Dedicated Versioned GCS State Bucket (gs://$StateBucket) ==="
    $bucketCheck = Invoke-External -FilePath "gcloud" -Arguments @(
        "storage", "buckets", "describe", "gs://$StateBucket",
        "--project=$ProjectId",
        "--format=value(name)"
    ) -AllowFailure

    if ($bucketCheck.ExitCode -ne 0) {
        if ($bucketCheck.Output -match "not found|404|NOT_FOUND|No URLs matched|NotFoundException") {
            Write-Host "Creating bucket gs://$StateBucket in $Region ..."
            Invoke-External -FilePath "gcloud" -Arguments @(
                "storage", "buckets", "create", "gs://$StateBucket",
                "--project=$ProjectId",
                "--location=$Region",
                "--default-storage-class=STANDARD",
                "--uniform-bucket-level-access",
                "--public-access-prevention"
            ) -ActionDescription "Create GCS state bucket gs://$StateBucket" `
              -ErrorHint "If the global bucket name is already taken, re-run with -StateBucket '<unique-name>'." | Out-Null
        }
        else {
            throw "ACTIONABLE ERROR: Failed to inspect bucket gs://$StateBucket. Output: $($bucketCheck.Output). Inspect storage permissions or bucket ownership and re-run."
        }
    }
    else {
        Write-Host "Bucket gs://$StateBucket already exists; enforcing hardening settings."
    }

    Invoke-External -FilePath "gcloud" -Arguments @(
        "storage", "buckets", "update", "gs://$StateBucket",
        "--project=$ProjectId",
        "--versioning",
        "--uniform-bucket-level-access",
        "--public-access-prevention"
    ) -ActionDescription "Enforce versioning, UBLA, and PAP on gs://$StateBucket" | Out-Null

    $stateUri = "gs://$StateBucket/$StatePrefix/default.tfstate"
    $stateCheck = Invoke-External -FilePath "gcloud" -Arguments @(
        "storage", "objects", "describe", $stateUri,
        "--project=$ProjectId",
        "--format=value(name)"
    ) -AllowFailure

    if ($stateCheck.ExitCode -ne 0) {
        if ($stateCheck.Output -match "not found|404|NOT_FOUND|No URLs matched|matched no objects") {
            Write-Host "Seeding initial empty Terraform v4 state at $stateUri (keeps RO plan SA strictly read-only) ..."
            $emptyStateJson = @{
                version           = 4
                terraform_version = "1.14.3"
                serial            = 0
                lineage           = [System.Guid]::NewGuid().ToString()
                outputs           = @{}
                resources         = @()
                check_results     = $null
            } | ConvertTo-Json -Depth 4
            $emptyStateFile = Write-TempUtf8NoBom -Content $emptyStateJson -Extension ".tfstate"

            Invoke-External -FilePath "gcloud" -Arguments @(
                "storage", "cp", $emptyStateFile, $stateUri,
                "--project=$ProjectId",
                "--content-type=application/json"
            ) -ActionDescription "Seed initial empty Terraform v4 state at $stateUri" `
              -ErrorHint "Ensure your active gcloud identity holds roles/storage.objectUser or roles/owner on '$ProjectId'." | Out-Null
        }
        else {
            throw "ACTIONABLE ERROR: Failed to inspect Terraform state object $stateUri. Output: $($stateCheck.Output)."
        }
    }
    else {
        Write-Host "Terraform state $stateUri already exists (skipping seed)."
    }

    Write-Host "=== 3. Ensure Project-Local WIF Pool ($WifPoolId) ==="
    $poolStateCheck = Invoke-External -FilePath "gcloud" -Arguments @(
        "iam", "workload-identity-pools", "describe", $WifPoolId,
        "--project=$ProjectId",
        "--location=global",
        "--format=value(state)"
    ) -AllowFailure

    if ($poolStateCheck.ExitCode -ne 0) {
        if ($poolStateCheck.Output -match "NOT_FOUND|not found|404") {
            Write-Host "Creating WIF pool $WifPoolId ..."
            Invoke-External -FilePath "gcloud" -Arguments @(
                "iam", "workload-identity-pools", "create", $WifPoolId,
                "--project=$ProjectId",
                "--location=global",
                "--display-name=GitHub Actions WIF Pool",
                "--description=Project-local OIDC pool for $GitHubRepo CI/CD"
            ) -ActionDescription "Create WIF pool $WifPoolId" `
              -ErrorHint "Ensure roles/iam.workloadIdentityPoolAdmin is granted on '$ProjectId'." | Out-Null
        }
        else {
            throw "ACTIONABLE ERROR: Failed to inspect WIF pool '$WifPoolId'. Output: $($poolStateCheck.Output)."
        }
    }
    elseif ($poolStateCheck.StdOut -eq "DELETED") {
        Write-Host "WIF pool $WifPoolId is soft-deleted; undeleting ..."
        Invoke-External -FilePath "gcloud" -Arguments @(
            "iam", "workload-identity-pools", "undelete", $WifPoolId,
            "--project=$ProjectId",
            "--location=global"
        ) -ActionDescription "Undelete WIF pool $WifPoolId" | Out-Null
    }
    elseif ($poolStateCheck.StdOut -eq "ACTIVE") {
        Write-Host "WIF pool $WifPoolId is ACTIVE."
    }
    else {
        throw "ACTIONABLE ERROR: Unexpected WIF pool state '$($poolStateCheck.StdOut)' for '$WifPoolId'. Inspect GCP IAM Workload Identity Pools console."
    }

    Write-Host "=== 4. Ensure GitHub OIDC WIF Provider ($WifProviderId) via --flags-file ==="
    $wifFlagsYaml = @"
--issuer-uri: "$GitHubOidcIssuer"
--attribute-mapping:
  google.subject: "assertion.sub"
  attribute.repository: "assertion.repository"
  attribute.repository_owner_id: "assertion.repository_owner_id"
  attribute.ref: "assertion.ref"
  attribute.job_workflow_ref: "assertion.job_workflow_ref"
  attribute.repo_ref_env: "assertion.repository + ':' + ('ref' in assertion ? assertion.ref : '') + ':' + ('environment' in assertion ? assertion.environment : '')"
--attribute-condition: "assertion.repository == '$GitHubRepo' && assertion.repository_owner_id == '$GitHubOwnerId' && assertion.repository_id == '$GitHubRepoId' && assertion.job_workflow_ref.startsWith('$GitHubRepo/.github/workflows/terraform.yml@')"
"@
    $wifFlagsFile = Write-TempUtf8NoBom -Content $wifFlagsYaml -Extension ".yaml"

    $provStateCheck = Invoke-External -FilePath "gcloud" -Arguments @(
        "iam", "workload-identity-pools", "providers", "describe", $WifProviderId,
        "--project=$ProjectId",
        "--location=global",
        "--workload-identity-pool=$WifPoolId",
        "--format=value(state)"
    ) -AllowFailure

    if ($provStateCheck.ExitCode -ne 0) {
        if ($provStateCheck.Output -match "NOT_FOUND|not found|404") {
            Write-Host "Creating WIF OIDC provider $WifProviderId ..."
            Invoke-External -FilePath "gcloud" -Arguments @(
                "iam", "workload-identity-pools", "providers", "create-oidc", $WifProviderId,
                "--project=$ProjectId",
                "--location=global",
                "--workload-identity-pool=$WifPoolId",
                "--display-name=GitHub OIDC Provider",
                "--flags-file=$wifFlagsFile"
            ) -ActionDescription "Create WIF OIDC provider $WifProviderId" `
              -ErrorHint "Inspect CEL condition syntax and verify roles/iam.workloadIdentityPoolAdmin on '$ProjectId'." | Out-Null
        }
        else {
            throw "ACTIONABLE ERROR: Failed to inspect WIF provider '$WifProviderId'. Output: $($provStateCheck.Output)."
        }
    }
    else {
        if ($provStateCheck.StdOut -eq "DELETED") {
            Write-Host "WIF provider $WifProviderId is soft-deleted; undeleting ..."
            Invoke-External -FilePath "gcloud" -Arguments @(
                "iam", "workload-identity-pools", "providers", "undelete", $WifProviderId,
                "--project=$ProjectId",
                "--location=global",
                "--workload-identity-pool=$WifPoolId"
            ) -ActionDescription "Undelete WIF provider $WifProviderId" | Out-Null
        }
        elseif ($provStateCheck.StdOut -ne "ACTIVE") {
            throw "ACTIONABLE ERROR: Unexpected WIF provider state '$($provStateCheck.StdOut)' for '$WifProviderId'. Inspect GCP IAM Workload Identity Pools console."
        }
        Write-Host "Updating WIF OIDC provider $WifProviderId to match desired mapping and condition ..."
        Invoke-External -FilePath "gcloud" -Arguments @(
            "iam", "workload-identity-pools", "providers", "update-oidc", $WifProviderId,
            "--project=$ProjectId",
            "--location=global",
            "--workload-identity-pool=$WifPoolId",
            "--flags-file=$wifFlagsFile"
        ) -ActionDescription "Update WIF OIDC provider $WifProviderId" | Out-Null
    }

    $WifProviderResourceName = "projects/$ProjectNumber/locations/global/workloadIdentityPools/$WifPoolId/providers/$WifProviderId"

    Write-Host "=== 5. Ensure RO and RW Terraform Service Accounts ==="
    $PlanSaEmail = Ensure-ServiceAccount -AccountId $PlanSaId `
        -DisplayName "GHA Terraform Plan (RO)" `
        -Description "Read-only Terraform plan identity for GitHub Actions PRs via WIF"

    $ApplySaEmail = Ensure-ServiceAccount -AccountId $ApplySaId `
        -DisplayName "GHA Terraform Apply (RW)" `
        -Description "Read-write Terraform apply identity strictly bound to main + gcp-apply via WIF"

    Write-Host "=== 6. Bind WIF Impersonation (roles/iam.workloadIdentityUser) ==="
    $planPrincipal = "principalSet://iam.googleapis.com/projects/$ProjectNumber/locations/global/workloadIdentityPools/$WifPoolId/attribute.repository/$GitHubRepo"
    $applyPrincipal = "principalSet://iam.googleapis.com/projects/$ProjectNumber/locations/global/workloadIdentityPools/$WifPoolId/attribute.repo_ref_env/$GitHubRepo`:refs/heads/main:$GitHubEnvName"

    Invoke-External -FilePath "gcloud" -Arguments @(
        "iam", "service-accounts", "add-iam-policy-binding", $PlanSaEmail,
        "--project=$ProjectId",
        "--role=roles/iam.workloadIdentityUser",
        "--member=$planPrincipal",
        "--condition=None",
        "--quiet"
    ) -ActionDescription "Bind WIF principalSet to RO plan SA" | Out-Null

    Invoke-External -FilePath "gcloud" -Arguments @(
        "iam", "service-accounts", "add-iam-policy-binding", $ApplySaEmail,
        "--project=$ProjectId",
        "--role=roles/iam.workloadIdentityUser",
        "--member=$applyPrincipal",
        "--condition=None",
        "--quiet"
    ) -ActionDescription "Bind main+gcp-apply WIF principalSet to RW apply SA" | Out-Null

    Write-Host "=== 7. Bind Least-Privilege Project & State Bucket IAM Roles ==="
    # Strict Story 1.1.2 least privilege: zero unconditional projectIamAdmin or serviceAccountAdmin.
    # Future Epics add delegated/conditioned workload roles strictly when needed.
    foreach ($role in @("roles/viewer", "roles/iam.securityReviewer")) {
        Ensure-ProjectIamBinding -MemberEmail $PlanSaEmail -Role $role
    }
    foreach ($role in @("roles/viewer", "roles/serviceusage.serviceUsageAdmin")) {
        Ensure-ProjectIamBinding -MemberEmail $ApplySaEmail -Role $role
    }

    Ensure-BucketIamBinding -BucketName $StateBucket -MemberEmail $PlanSaEmail -Role "roles/storage.objectViewer"
    Ensure-BucketIamBinding -BucketName $StateBucket -MemberEmail $ApplySaEmail -Role "roles/storage.objectUser"

    Write-Host "=== 8. Ensure GitHub Environment '$GitHubEnvName' (main only, preserving existing rules) ==="
    $envGet = Invoke-External -FilePath "gh" -Arguments @(
        "api", "--method", "GET",
        "repos/$GitHubRepo/environments/$GitHubEnvName"
    ) -AllowFailure

    $needsEnvPut = $true
    if ($envGet.ExitCode -eq 0) {
        $existingEnv = $envGet.StdOut | ConvertFrom-Json
        if ($existingEnv.deployment_branch_policy -and $existingEnv.deployment_branch_policy.custom_branch_policies -eq $true) {
            Write-Host "GitHub Environment '$GitHubEnvName' already exists with custom_branch_policies enabled (preserving existing reviewers/wait timers)."
            $needsEnvPut = $false
        }
    }

    if ($needsEnvPut) {
        $envPayloadJson = @{
            deployment_branch_policy = @{
                protected_branches     = $false
                custom_branch_policies = $true
            }
        } | ConvertTo-Json -Depth 4
        $envPayloadFile = Write-TempUtf8NoBom -Content $envPayloadJson -Extension ".json"

        Invoke-External -FilePath "gh" -Arguments @(
            "api", "--method", "PUT",
            "repos/$GitHubRepo/environments/$GitHubEnvName",
            "--input", $envPayloadFile
        ) -ActionDescription "Create/update GitHub Environment '$GitHubEnvName'" `
          -ErrorHint "Ensure your gh CLI token holds 'repo' admin permissions on $GitHubRepo." | Out-Null
    }

    $policiesResp = Invoke-External -FilePath "gh" -Arguments @(
        "api", "--method", "GET",
        "repos/$GitHubRepo/environments/$GitHubEnvName/deployment-branch-policies"
    ) -ActionDescription "List deployment branch policies for '$GitHubEnvName'"

    $existingPolicies = ($policiesResp.StdOut | ConvertFrom-Json).branch_policies
    $hasMainPolicy = @($existingPolicies | Where-Object { $_.name -eq "main" -and $_.type -eq "branch" }).Count -gt 0

    if (-not $hasMainPolicy) {
        $branchPayloadJson = @{
            name = "main"
            type = "branch"
        } | ConvertTo-Json -Depth 2
        $branchPayloadFile = Write-TempUtf8NoBom -Content $branchPayloadJson -Extension ".json"

        Invoke-External -FilePath "gh" -Arguments @(
            "api", "--method", "POST",
            "repos/$GitHubRepo/environments/$GitHubEnvName/deployment-branch-policies",
            "--input", $branchPayloadFile
        ) -ActionDescription "Add 'main' branch policy to GitHub Environment '$GitHubEnvName'" | Out-Null
        Write-Host "Added 'main' branch deployment policy to '$GitHubEnvName'."
    }
    else {
        Write-Host "GitHub Environment '$GitHubEnvName' already allows branch 'main' (skipping create)."
    }

    Write-Host "=== 9. Populate 7 GitHub Actions Secrets via stdin (values not echoed or passed on argv) ==="
    $secretsToSet = [ordered]@{
        "GCP_PROJECT_ID"         = $ProjectId
        "GCP_PROJECT_NUMBER"     = $ProjectNumber
        "TF_STATE_BUCKET"        = $StateBucket
        "TF_STATE_PREFIX"        = $StatePrefix
        "GCP_WIF_PROVIDER"       = $WifProviderResourceName
        "GCP_TERRAFORM_SA_PLAN"  = $PlanSaEmail
        "GCP_TERRAFORM_SA_APPLY" = $ApplySaEmail
    }

    foreach ($entry in $secretsToSet.GetEnumerator()) {
        Set-GitHubSecretFromStdin -SecretName $entry.Key -SecretValue $entry.Value -Repo $GitHubRepo
        Write-Host "Configured secret: $($entry.Key)"
    }

    Write-Host ""
    Write-Host "=== Bootstrap Complete ==="
    Write-Host "Wait ~60 seconds for GCP IAM / WIF propagation before opening or re-running the PR."
    Write-Host ""
    Write-Host "Manual GitHub Web UI Hardening Checklist (2 quick checks):"
    Write-Host "  1. Settings -> Actions -> General -> Fork pull request workflows from outside collaborators:"
    Write-Host "     Select 'Require approval for all outside collaborators'."
    Write-Host "  2. Settings -> Rules -> Rulesets:"
    Write-Host "     Verify 'main' requires pull requests before merging, blocks force-pushes, and blocks deletion."
}
finally {
    foreach ($file in $TempFiles) {
        if (Test-Path $file) {
            Remove-Item -Path $file -Force -ErrorAction SilentlyContinue
        }
    }
}
