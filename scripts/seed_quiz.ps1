# 用教师账号给演示作业发布 3 道测验题（只需跑一次）
$ErrorActionPreference = 'Stop'
$base = 'http://127.0.0.1:8000/api/v1'

Write-Host ''
Write-Host '=== 发布演示测验题 ===' -ForegroundColor Cyan

# 1) 教师登录
$body = @{ username = 'demo_teacher'; password = 'Demo123456' } | ConvertTo-Json
$login = Invoke-RestMethod -Uri "$base/auth/login" -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 10
$token = $login.data.access_token
if (-not $token) { throw '教师登录失败' }
Write-Host '  [1/3] 教师登录成功' -ForegroundColor Green

# 2) 取第一条作业
$assignments = Invoke-RestMethod -Uri "$base/assignments" -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 10
$list = @($assignments.data)
if ($list.Count -eq 0) { throw '没有作业，先跑 seed-demo' }
$id = $list[0].id
Write-Host ("  [2/3] 目标作业：" + $list[0].title + " (id=" + $id + ")") -ForegroundColor Green

# 3) 发布题目
$payload = @{
    questions = @(
        @{
            prompt = 'Cov(X,Y)=0 意味着什么？'
            options = @('X 与 Y 独立', 'E(XY)=E(X)E(Y)', 'X 与 Y 没有任何关系')
            correct_option = 1
        },
        @{
            prompt = 'X 在 {-1,0,1} 上均匀分布，Y=X²，则：'
            options = @('Cov=0 且独立', 'Cov≠0', 'Cov=0 但不独立')
            correct_option = 2
        },
        @{
            prompt = '以下哪种情形下，不相关等价于独立？'
            options = @('X、Y 各自服从正态分布', '(X,Y) 服从联合正态分布', '任何连续分布')
            correct_option = 1
        }
    )
} | ConvertTo-Json -Depth 6 -Compress

try {
    $result = Invoke-RestMethod -Uri "$base/assignments/$id/quiz/questions" -Method Put -Body $payload `
        -ContentType 'application/json; charset=utf-8' -Headers @{ Authorization = "Bearer $token" } -TimeoutSec 10
    Write-Host ("  [3/3] 已发布 " + @($result.data).Count + " 道题") -ForegroundColor Green
} catch {
    $code = $_.Exception.Response.StatusCode.value__
    if ($code -eq 409) {
        Write-Host '  题目已发布过且已有学生开始作答，锁定了（409 quiz_locked）' -ForegroundColor Yellow
    } else {
        throw
    }
}

Write-Host ''
Write-Host '完成。现在学生端：授课 → 我的作业 → 点进去 → 做独立测验' -ForegroundColor Cyan
Write-Host ''
Read-Host '按回车关闭'
