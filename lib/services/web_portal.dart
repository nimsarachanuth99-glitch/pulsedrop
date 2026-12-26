import 'dart:convert';

import '../models/models.dart';
import '../utils/formatters.dart';

/// Builds a sleek, self-contained HTML5 Quick Drop portal served over LAN.
/// Users who scan the QR code without installing the app can send/receive files & text immediately.
String buildWebPortalHtml({
  required DeviceInfo host,
  required List<StagedFile> sharedFiles,
  required String downloadToken,
  required bool requiresPin,
}) {
  final escapedAlias = const HtmlEscape().convert(host.alias);
  final fileCards = sharedFiles.isEmpty
      ? ''
      : sharedFiles
          .map((f) => '''
      <a class="file-row" href="/download/$downloadToken/${f.id}">
        <div class="file-info">
          <div class="file-name">${const HtmlEscape().convert(f.name)}</div>
          <div class="file-meta">${formatBytes(f.size)}</div>
        </div>
        <span class="dl-btn">Download</span>
      </a>
    ''')
          .join('\n');

  final downloadSection = sharedFiles.isEmpty
      ? ''
      : '''
    <section class="card">
      <h2>Files ready to download</h2>
      <div class="file-list">$fileCards</div>
    </section>
  ''';

  final pinField = requiresPin
      ? '''
    <div class="field">
      <label for="pin">Device PIN (required)</label>
      <input id="pin" type="password" inputmode="numeric" maxlength="6" placeholder="Enter 6-digit PIN" />
    </div>
  '''
      : '';

  return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width,initial-scale=1" />
<title>PulseDrop — $escapedAlias</title>
<style>
  :root {
    --bg: #0b0e1a;
    --card: #13182b;
    --border: rgba(255,255,255,0.09);
    --text: #f3f5ff;
    --muted: #98a2c3;
    --accent: #6366f1;
    --accent2: #22d3ee;
    --ok: #22c55e;
    --err: #ef4444;
  }
  * { box-sizing: border-box; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif; }
  body { margin: 0; background: radial-gradient(circle at top, #171f3d 0%, var(--bg) 60%); color: var(--text); min-height: 100vh; padding: 24px 16px; }
  .wrap { max-width: 560px; margin: 0 auto; display: flex; flex-direction: column; gap: 16px; }
  .brand { display: flex; align-items: center; gap: 12px; }
  .logo { width: 44px; height: 44px; border-radius: 14px; background: linear-gradient(135deg, var(--accent), var(--accent2)); display: grid; place-items: center; font-weight: 800; font-size: 20px; box-shadow: 0 10px 30px rgba(99,102,241,0.35); }
  h1 { margin: 0; font-size: 20px; letter-spacing: -0.02em; }
  .sub { margin: 2px 0 0; color: var(--muted); font-size: 13px; }
  .card { background: rgba(19,24,43,0.9); border: 1px solid var(--border); border-radius: 20px; padding: 18px; backdrop-filter: blur(12px); }
  h2 { margin: 0 0 12px; font-size: 14px; text-transform: uppercase; letter-spacing: 0.08em; color: var(--muted); }
  .drop { border: 2px dashed rgba(99,102,241,0.45); border-radius: 16px; padding: 28px 16px; text-align: center; cursor: pointer; transition: .2s; background: rgba(99,102,241,0.06); }
  .drop.over { border-color: var(--accent2); background: rgba(34,211,238,0.1); }
  .drop p { margin: 6px 0 0; color: var(--muted); font-size: 13px; }
  input[type=file] { display: none; }
  .field { margin-bottom: 12px; }
  label { display: block; font-size: 12px; color: var(--muted); margin-bottom: 6px; }
  input[type=password], textarea { width: 100%; border: 1px solid var(--border); background: #0c1020; color: var(--text); border-radius: 12px; padding: 12px; font-size: 14px; outline: none; }
  textarea { min-height: 76px; resize: vertical; }
  .btn { width: 100%; border: 0; border-radius: 12px; padding: 13px 16px; font-size: 14px; font-weight: 600; color: #fff; background: linear-gradient(135deg, var(--accent), #4f46e5); cursor: pointer; margin-top: 10px; }
  .btn:disabled { opacity: 0.5; cursor: not-allowed; }
  .status { margin-top: 10px; font-size: 13px; color: var(--muted); }
  .status.ok { color: var(--ok); }
  .status.err { color: var(--err); }
  .bar { height: 6px; border-radius: 99px; background: rgba(255,255,255,0.08); overflow: hidden; margin-top: 8px; display: none; }
  .bar > div { height: 100%; width: 0%; background: linear-gradient(90deg, var(--accent), var(--accent2)); transition: width .12s; }
  .file-list { display: flex; flex-direction: column; gap: 8px; }
  .file-row { display: flex; align-items: center; justify-content: space-between; text-decoration: none; color: inherit; background: rgba(255,255,255,0.03); border: 1px solid var(--border); padding: 12px; border-radius: 12px; }
  .file-name { font-size: 14px; font-weight: 600; word-break: break-all; }
  .file-meta { font-size: 12px; color: var(--muted); margin-top: 2px; }
  .dl-btn { background: rgba(34,211,238,0.16); color: var(--accent2); padding: 6px 12px; border-radius: 10px; font-size: 12px; font-weight: 600; }
</style>
</head>
<body>
<div class="wrap">
  <div class="brand">
    <div class="logo">P</div>
    <div>
      <h1>PulseDrop</h1>
      <p class="sub">Connected to <strong>$escapedAlias</strong> (${const HtmlEscape().convert(host.ip)}:${host.port})</p>
    </div>
  </div>

  $downloadSection

  <section class="card">
    <h2>Send files to $escapedAlias</h2>
    $pinField
    <div class="drop" id="drop">
      <strong>Tap to choose files</strong>
      <p>or drag &amp; drop files here</p>
      <input id="fileInput" type="file" multiple />
    </div>
    <button class="btn" id="sendBtn" disabled>Select files to send</button>
    <div class="bar" id="bar"><div id="barFill"></div></div>
    <div class="status" id="status"></div>
  </section>

  <section class="card">
    <h2>Send text or link</h2>
    <textarea id="msg" placeholder="Paste text or URL..."></textarea>
    <button class="btn" id="msgBtn">Send text</button>
    <div class="status" id="msgStatus"></div>
  </section>
</div>
<script>
  const drop = document.getElementById('drop');
  const fileInput = document.getElementById('fileInput');
  const sendBtn = document.getElementById('sendBtn');
  const statusEl = document.getElementById('status');
  const bar = document.getElementById('bar');
  const barFill = document.getElementById('barFill');
  let selectedFiles = [];

  function getPin() {
    const el = document.getElementById('pin');
    return el ? el.value.trim() : '';
  }

  function updateFiles(list) {
    selectedFiles = Array.from(list || []);
    if (selectedFiles.length === 0) {
      sendBtn.disabled = true;
      sendBtn.textContent = 'Select files to send';
    } else {
      sendBtn.disabled = false;
      sendBtn.textContent = 'Send ' + selectedFiles.length + ' file(s)';
    }
  }

  drop.addEventListener('click', () => fileInput.click());
  fileInput.addEventListener('change', (e) => updateFiles(e.target.files));
  drop.addEventListener('dragover', (e) => { e.preventDefault(); drop.classList.add('over'); });
  drop.addEventListener('dragleave', () => drop.classList.remove('over'));
  drop.addEventListener('drop', (e) => { e.preventDefault(); drop.classList.remove('over'); updateFiles(e.dataTransfer.files); });

  sendBtn.addEventListener('click', async () => {
    if (!selectedFiles.length) return;
    sendBtn.disabled = true;
    bar.style.display = 'block';
    statusEl.className = 'status';
    statusEl.textContent = 'Requesting approval on device...';
    const pin = getPin();

    try {
      const offerResp = await fetch('/api/transfer/request', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          pin,
          sender: { id: 'web-' + Date.now(), alias: 'Web Browser', platform: 'web', port: 0 },
          files: selectedFiles.map((f, i) => ({ id: 'w' + i, name: f.name, relativePath: f.name, size: f.size, mimeType: f.type || 'application/octet-stream' }))
        })
      });
      const offerData = await offerResp.json();
      if (!offerResp.ok) throw new Error(offerData.error || 'Transfer declined');

      const { sessionId, token } = offerData;
      for (let i = 0; i < selectedFiles.length; i++) {
        const f = selectedFiles[i];
        statusEl.textContent = 'Sending ' + (i + 1) + '/' + selectedFiles.length + ': ' + f.name;
        await new Promise((resolve, reject) => {
          const xhr = new XMLHttpRequest();
          xhr.open('POST', '/api/transfer/upload?sessionId=' + encodeURIComponent(sessionId) + '&fileId=w' + i + '&token=' + encodeURIComponent(token));
          xhr.setRequestHeader('X-File-Name', encodeURIComponent(f.name));
          xhr.setRequestHeader('X-Relative-Path', encodeURIComponent(f.name));
          xhr.setRequestHeader('X-File-Size', String(f.size));
          xhr.upload.onprogress = (ev) => {
            if (ev.lengthComputable) {
              const pct = Math.round((ev.loaded / ev.total) * 100);
              barFill.style.width = pct + '%';
            }
          };
          xhr.onload = () => xhr.status >= 200 && xhr.status < 300 ? resolve() : reject(new Error('Upload failed'));
          xhr.onerror = () => reject(new Error('Network error'));
          xhr.send(f);
        });
      }
      barFill.style.width = '100%';
      statusEl.className = 'status ok';
      statusEl.textContent = 'All files sent!';
      updateFiles([]);
    } catch (err) {
      statusEl.className = 'status err';
      statusEl.textContent = err.message || 'Transfer failed';
      sendBtn.disabled = false;
    }
  });

  document.getElementById('msgBtn').addEventListener('click', async () => {
    const text = document.getElementById('msg').value.trim();
    const out = document.getElementById('msgStatus');
    if (!text) return;
    out.className = 'status';
    out.textContent = 'Sending...';
    try {
      const resp = await fetch('/api/clipboard', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          pin: getPin(),
          text,
          sender: { id: 'web-msg', alias: 'Web Browser', platform: 'web', port: 0 }
        })
      });
      const data = await resp.json();
      if (!resp.ok) throw new Error(data.error || 'Failed');
      out.className = 'status ok';
      out.textContent = 'Sent!';
      document.getElementById('msg').value = '';
    } catch (err) {
      out.className = 'status err';
      out.textContent = err.message || 'Failed to send';
    }
  });
</script>
</body>
</html>''';
}
