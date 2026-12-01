# Marinho - Gestao Contabil Inteligente - servidor local (so responde neste computador)
# - serve o app (pasta app)
# - guarda o banco de dados em dados\banco.json, com copia automatica diaria em dados\backups
# - instala atualizacoes enviadas pelo proprio app (guarda a versao anterior em versoes\)
param([int]$Porta = 8787)
$ErrorActionPreference = 'Stop'
$VERSAO = '2.1'
$base    = $PSScriptRoot
$raiz    = Join-Path $base 'app'
$dados   = Join-Path $base 'dados'
$backups = Join-Path $dados 'backups'
$versoes = Join-Path $base 'versoes'
$banco   = Join-Path $dados 'banco.json'
foreach ($d in @($dados, $backups, $versoes)) { if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d | Out-Null } }
$utf8 = New-Object System.Text.UTF8Encoding($false)
$tipos = @{ '.html'='text/html; charset=utf-8'; '.js'='text/javascript; charset=utf-8'; '.css'='text/css'; '.png'='image/png';
  '.json'='application/json'; '.webmanifest'='application/manifest+json'; '.wasm'='application/wasm'; '.svg'='image/svg+xml'; '.ico'='image/x-icon' }

function Json([string]$s) { return '"' + ($s -replace '\\','\\' -replace '"','\"') + '"' }
function Responder($c, [int]$code, [string]$texto, [string]$tipo) {
  $b = $utf8.GetBytes($texto)
  $c.Response.StatusCode = $code
  $c.Response.ContentType = $tipo
  $c.Response.Headers.Add('Cache-Control', 'no-store')
  $c.Response.ContentLength64 = $b.Length
  $c.Response.OutputStream.Write($b, 0, $b.Length)
  $c.Response.Close()
}
function Ok($c, [string]$json) { Responder $c 200 $json 'application/json; charset=utf-8' }
function Erro($c, [int]$code, [string]$msg) { Responder $c $code ('{"ok":false,"erro":' + (Json $msg) + '}') 'application/json; charset=utf-8' }
function LerCorpo($c) { $ms = New-Object System.IO.MemoryStream; $c.Request.InputStream.CopyTo($ms); return ,$ms.ToArray() }
function Podar([string]$pasta, [string]$filtro, [int]$manter) {
  Get-ChildItem -Path $pasta -Filter $filtro | Sort-Object LastWriteTime -Descending | Select-Object -Skip $manter | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}
function BackupDoDia {
  if (-not (Test-Path $banco)) { return }
  $alvo = Join-Path $backups ('banco-' + (Get-Date -Format 'yyyy-MM-dd') + '.json')
  if (-not (Test-Path $alvo)) { Copy-Item $banco $alvo; Podar $backups 'banco-*.json' 60 }
}

# ---------- atualizacao (manual pelo app ou automatica por pasta sincronizada do Google Drive/OneDrive) ----------
$cfgPasta = Join-Path $dados 'pasta-atualizacao.txt'
$estado = @{ ultima = $null; instalada = ''; erro = ''; pasta = '' }
function VersaoApp { $f = Join-Path $raiz 'versao.txt'; if (Test-Path $f) { return ([IO.File]::ReadAllText($f)).Trim() } return '0' }
function NumVersao([string]$v) { $p = @(($v -replace '[^0-9.]', '').Split('.') | Where-Object { $_ -ne '' } | ForEach-Object { [int64]$_ }); while ($p.Count -lt 5) { $p += 0 }; return $p }
function MaisNova([string]$a, [string]$b) { $x = NumVersao $a; $y = NumVersao $b; for ($i = 0; $i -lt 5; $i++) { if ($x[$i] -gt $y[$i]) { return $true }; if ($x[$i] -lt $y[$i]) { return $false } }; return $false }
function PastaAtualizacao {
  if (Test-Path $cfgPasta) { $p = ([IO.File]::ReadAllText($cfgPasta)).Trim(); if ($p -and (Test-Path $p)) { return $p } }
  $nomes = @('Marinho - Atualizacoes do App', 'Marinho - Atualizações do App')
  $raizes = @()
  foreach ($d in Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue) { foreach ($m in @('Meu Drive', 'My Drive')) { $raizes += (Join-Path $d.Root $m) } }
  $raizes += (Join-Path $env:USERPROFILE 'Google Drive'); $raizes += (Join-Path $env:USERPROFILE 'Meu Drive'); if ($env:OneDrive) { $raizes += $env:OneDrive }
  foreach ($r in $raizes) { foreach ($n in $nomes) { $c = Join-Path $r $n; if (Test-Path $c) { return $c } } }
  return ''
}
function InstalarPacote([string]$zip, [bool]$permitirServidor) {
  $carimbo = Get-Date -Format 'yyyy-MM-dd-HHmmss'
  $tmpDir = Join-Path $env:TEMP ('marinho-atualizacao-' + $carimbo)
  Expand-Archive -Path $zip -DestinationPath $tmpDir -Force
  $novo = $null
  if (Test-Path (Join-Path $tmpDir 'app\index.html')) { $novo = Join-Path $tmpDir 'app' }
  elseif (Test-Path (Join-Path $tmpDir 'index.html')) { $novo = $tmpDir }
  if (-not $novo) { Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue; throw 'pacote sem index.html' }
  $anterior = Join-Path $versoes ('app-' + $carimbo)
  Copy-Item -Recurse $raiz $anterior
  Copy-Item -Recurse -Force (Join-Path $novo '*') $raiz
  $n = @(Get-ChildItem -Recurse -File $novo).Count
  if ($permitirServidor) { foreach ($extra in @('servidor.ps1', 'abrir.vbs', 'LEIA-ME.txt')) { $f = Join-Path $tmpDir $extra; if (($novo -ne $tmpDir) -and (Test-Path $f)) { Copy-Item -Force $f (Join-Path $base $extra) } } }
  Podar $versoes 'app-*' 5
  Remove-Item -Recurse -Force $tmpDir -ErrorAction SilentlyContinue
  return @{ arquivos = $n; anterior = ('versoes\app-' + $carimbo) }
}
# Automatica: so troca os arquivos do app (pasta app). O servidor nunca e trocado sozinho.
function VerificarAtualizacao {
  $estado.ultima = Get-Date; $estado.erro = ''
  try {
    $p = PastaAtualizacao; $estado.pasta = $p
    if (-not $p) { return }
    $atual = VersaoApp; $melhor = $null; $melhorV = $atual
    foreach ($f in Get-ChildItem -Path $p -Filter 'Marinho-Atualizacao-*.zip' -ErrorAction SilentlyContinue) {
      $v = $f.BaseName -replace '^Marinho-Atualizacao-', ''
      if (MaisNova $v $melhorV) { $melhor = $f; $melhorV = $v }
    }
    if ($melhor) { $tmp = Join-Path $env:TEMP ('marinho-auto-' + [guid]::NewGuid().ToString() + '.zip'); Copy-Item $melhor.FullName $tmp; $null = InstalarPacote $tmp $false; Remove-Item -Force $tmp -ErrorAction SilentlyContinue; $estado.instalada = $melhorV }
  } catch { $estado.erro = $_.Exception.Message }
}
VerificarAtualizacao

$l = New-Object System.Net.HttpListener
$l.Prefixes.Add("http://localhost:$Porta/")
try { $l.Start() } catch { exit 0 }   # porta ocupada = o app ja esta aberto
while ($l.IsListening) {
  try { $c = $l.GetContext() } catch { break }
  if ((-not $estado.ultima) -or (((Get-Date) - $estado.ultima).TotalMinutes -ge 10)) { VerificarAtualizacao }
  try {
    $req = $c.Request
    $p = [Uri]::UnescapeDataString($req.Url.AbsolutePath)
    if ($p.StartsWith('/api/')) {
      # so aceita chamadas do proprio app (bloqueia sites abertos no navegador)
      $origem = $req.Headers['Origin']
      if ($req.Headers['X-Marinho'] -ne '1' -or ($origem -and $origem -ne "http://localhost:$Porta")) { Erro $c 403 'acesso negado'; continue }
      $m = $req.HttpMethod
      if ($p -eq '/api/dados' -and $m -eq 'GET') {
        $conteudo = 'null'; if (Test-Path $banco) { $conteudo = [IO.File]::ReadAllText($banco, $utf8) }
        Ok $c ('{"ok":true,"versao":' + (Json $VERSAO) + ',"pasta":' + (Json $dados) + ',"banco":' + $conteudo + '}')
      }
      elseif ($p -eq '/api/dados' -and $m -eq 'PUT') {
        $bytes = LerCorpo $c
        $texto = $utf8.GetString($bytes)
        if (-not $texto.StartsWith('{"salvoEm":')) { Erro $c 400 'conteudo invalido'; continue }
        BackupDoDia
        $tmp = $banco + '.tmp'
        [IO.File]::WriteAllBytes($tmp, $bytes)
        Move-Item -Force $tmp $banco
        Ok $c '{"ok":true}'
      }
      elseif ($p -eq '/api/backups' -and $m -eq 'GET') {
        $itens = @(Get-ChildItem -Path $backups -Filter 'banco-*.json' | Sort-Object Name -Descending | ForEach-Object { '{"nome":' + (Json $_.Name) + ',"tamanho":' + $_.Length + '}' })
        Ok $c ('{"ok":true,"pasta":' + (Json $dados) + ',"backups":[' + ($itens -join ',') + ']}')
      }
      elseif ($p -eq '/api/backup-agora' -and $m -eq 'POST') {
        if (Test-Path $banco) { Copy-Item $banco (Join-Path $backups ('banco-' + (Get-Date -Format 'yyyy-MM-dd-HHmmss') + '.json')); Podar $backups 'banco-*.json' 60 }
        Ok $c '{"ok":true}'
      }
      elseif ($p -eq '/api/restaurar' -and $m -eq 'POST') {
        $nome = ''; $t = $utf8.GetString((LerCorpo $c)); if ($t -match '"nome"\s*:\s*"([^"]+)"') { $nome = $matches[1] }
        if ($nome -notmatch '^banco-\d{4}-\d{2}-\d{2}(-\d{6})?\.json$') { Erro $c 400 'nome de backup invalido'; continue }
        $orig = Join-Path $backups $nome
        if (-not (Test-Path $orig)) { Erro $c 404 'backup nao encontrado'; continue }
        if (Test-Path $banco) { Copy-Item $banco (Join-Path $backups ('banco-' + (Get-Date -Format 'yyyy-MM-dd-HHmmss') + '.json')) }
        Copy-Item -Force $orig $banco
        Ok $c '{"ok":true}'
      }
      elseif ($p -eq '/api/atualizar' -and $m -eq 'POST') {
        $bytes = LerCorpo $c
        if ($bytes.Length -lt 100 -or $bytes[0] -ne 0x50 -or $bytes[1] -ne 0x4B) { Erro $c 400 'o arquivo nao e um .zip'; continue }
        $zip = Join-Path $env:TEMP ('marinho-manual-' + [guid]::NewGuid().ToString() + '.zip')
        [IO.File]::WriteAllBytes($zip, $bytes)
        try { $r = InstalarPacote $zip $true } catch { Remove-Item -Force $zip -ErrorAction SilentlyContinue; Erro $c 400 $_.Exception.Message; continue }
        Remove-Item -Force $zip -ErrorAction SilentlyContinue
        Ok $c ('{"ok":true,"arquivos":' + $r.arquivos + ',"anterior":' + (Json $r.anterior) + '}')
      }
      elseif ($p -eq '/api/atualizacao' -and $m -eq 'GET') {
        $u = ''; if ($estado.ultima) { $u = $estado.ultima.ToString('dd/MM/yyyy HH:mm') }
        Ok $c ('{"ok":true,"versaoApp":' + (Json (VersaoApp)) + ',"servidor":' + (Json $VERSAO) + ',"pasta":' + (Json $estado.pasta) + ',"ultima":' + (Json $u) + ',"instalada":' + (Json $estado.instalada) + ',"erro":' + (Json $estado.erro) + '}')
      }
      elseif ($p -eq '/api/atualizacao/verificar' -and $m -eq 'POST') { $null = LerCorpo $c; VerificarAtualizacao; Ok $c ('{"ok":true,"versaoApp":' + (Json (VersaoApp)) + ',"pasta":' + (Json $estado.pasta) + ',"erro":' + (Json $estado.erro) + '}') }
      elseif ($p -eq '/api/atualizacao/pasta' -and $m -eq 'POST') {
        $t = $utf8.GetString((LerCorpo $c)); $pasta = ''; if ($t -match '"pasta"\s*:\s*"((?:[^"\\]|\\.)*)"') { $pasta = $matches[1] -replace '\\\\', '\' }
        if ($pasta -and -not (Test-Path $pasta)) { Erro $c 400 'pasta nao encontrada neste computador'; continue }
        [IO.File]::WriteAllText($cfgPasta, $pasta, $utf8); VerificarAtualizacao
        Ok $c ('{"ok":true,"pasta":' + (Json $estado.pasta) + ',"versaoApp":' + (Json (VersaoApp)) + '}')
      }
      else { Erro $c 404 'rota desconhecida' }
      continue
    }
    # arquivos do app
    $rel = $p.TrimStart('/'); if ($rel -eq '') { $rel = 'index.html' }
    $f = [IO.Path]::GetFullPath((Join-Path $raiz $rel))
    if (-not $f.StartsWith($raiz) -or -not (Test-Path $f -PathType Leaf)) { Responder $c 404 'nao encontrado' 'text/plain'; continue }
    $b = [IO.File]::ReadAllBytes($f)
    $ext = [IO.Path]::GetExtension($f).ToLower()
    $tipo = 'application/octet-stream'; if ($tipos.ContainsKey($ext)) { $tipo = $tipos[$ext] }
    $c.Response.ContentType = $tipo
    $c.Response.Headers.Add('Cache-Control', 'no-cache')
    $c.Response.ContentLength64 = $b.Length
    $c.Response.OutputStream.Write($b, 0, $b.Length)
    $c.Response.Close()
  } catch {
    try { Erro $c 500 $_.Exception.Message } catch { }
  }
}
