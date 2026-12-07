function fmtTime(ts) {
  if (!ts) return '-';
  return new Date(ts).toLocaleTimeString('id-ID', {hour:'2-digit',minute:'2-digit',second:'2-digit'});
}

function ago(ts) {
  const s = Math.floor((Date.now() - ts) / 1000);
  if (s < 5) return 'baru saja';
  if (s < 60) return s + ' detik lalu';
  if (s < 3600) return Math.floor(s/60) + ' menit lalu';
  return Math.floor(s/3600) + ' jam lalu';
}

function renderDevices(devices) {
  const grid = document.getElementById('grid');
  if (!devices.length) {
    grid.innerHTML = '<div class="empty">Belum ada device melaporkan heartbeat.</div>';
    return;
  }
  grid.innerHTML = devices.map(d => {
    const accHtml = d.accounts.length
      ? d.accounts.map(a => `
        <div class="acc">
          <div>
            <div class="name"><span class="dot ${a.active?'on':'off'}"></span>${a.username}</div>
            <div class="pkg">${a.packageName}</div>
            <div class="meta">Terakhir: ${ago(a.lastSeen)}</div>
            ${a.kickCount ? `<div class="kick">Kick ${a.kickCount}×${a.lastReason ? ' · ' + a.lastReason : ''}</div>` : ''}
          </div>
          <span class="badge ${a.active?'online':'offline'}">${a.active?'AKTIF':'MATI'}</span>
        </div>`).join('')
      : '<div style="color:var(--dim);padding:10px 0">Belum ada akun login.</div>';
    return `
      <div class="device open">
        <div class="hd" onclick="this.parentElement.classList.toggle('open')">
          <div>
            <h2>${d.name}</h2>
            <div class="hwid">${d.hwid} · ${d.ip}</div>
          </div>
          <div style="text-align:right">
            <span class="badge ${d.online?'online':'offline'}">${d.online?'ONLINE':'OFFLINE'}</span>
            <div class="chevron">▸</div>
          </div>
        </div>
        <div class="accounts">${accHtml}</div>
      </div>`;
  }).join('');
}

function renderEvents(events) {
  const evlist = document.getElementById('evlist');
  evlist.innerHTML = events.length
    ? events.map(e => `
      <div class="ev">
        <span class="t">${fmtTime(e.t)}</span>
        <span class="type ${e.type}">${e.type}</span>
        <span>${e.username || '-'} <span style="color:var(--dim)">· ${e.packageName || ''} · ${e.reason || ''}</span></span>
      </div>`).join('')
    : '<div class="empty">Belum ada event.</div>';
}

async function load() {
  try {
    const [devRes, evRes] = await Promise.all([
      fetch('/api/devices').then(r => r.json()),
      fetch('/api/events?limit=100').then(r => r.json()),
    ]);
    const devices = devRes.devices || [];
    const events = evRes.events || [];

    let online = 0, accountsActive = 0, kickTotal = 0;
    devices.forEach(d => {
      if (d.online) online++;
      d.accounts.forEach(a => {
        if (a.active) accountsActive++;
        kickTotal += a.kickCount;
      });
    });
    document.getElementById('st-dev').textContent = online;
    document.getElementById('st-acc').textContent = accountsActive;
    document.getElementById('st-kick').textContent = kickTotal;
    document.getElementById('sub').textContent =
      `${devices.length} device terdaftar · update ${new Date().toLocaleTimeString('id-ID')}`;
    renderDevices(devices);
    renderEvents(events);
  } catch (err) {
    document.getElementById('sub').textContent = 'Gagal memuat: ' + err.message;
  }
}

load();
setInterval(load, 5000);
