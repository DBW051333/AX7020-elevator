const byId = (name) => document.getElementById(name);
const selected = { up: new Set(), down: new Set() };
let latest = null;
let sending = false;
let hasLog = false;
let setupTouched = false;
const floorList = (mask) => Array.from({ length: 8 }, (_, index) => index + 1).filter((floor) => mask & (1 << (floor - 1)));
const describe = (floors) => floors.length ? floors.join('、') + ' 楼' : '无';
const maskFor = (direction) => [...selected[direction]].reduce((mask, floor) => mask | (1 << (floor - (direction === 'up' ? 1 : 2))), 0);

for (let floor = 8; floor >= 1; floor--) {
  const row = document.createElement('div');
  row.className = 'call-row';
  const label = document.createElement('span');
  label.className = 'floor-label';
  label.textContent = `${floor} F`;
  row.append(label);
  for (const direction of ['up', 'down']) {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'call-key';
    button.textContent = direction === 'up' ? '↑' : '↓';
    button.disabled = direction === 'up' ? floor === 8 : floor === 1;
    button.setAttribute('aria-label', `${floor}楼${direction === 'up' ? '上行' : '下行'}`);
    button.setAttribute('aria-pressed', 'false');
    button.dataset.direction = direction;
    button.dataset.floor = floor;
    button.addEventListener('click', () => {
      if (selected[direction].has(floor)) selected[direction].delete(floor);
      else selected[direction].add(floor);
      renderSelection();
    });
    row.append(button);
  }
  byId('hall-grid').append(row);
}

function renderSelection() {
  for (const button of document.querySelectorAll('.call-key')) {
    const active = selected[button.dataset.direction].has(Number(button.dataset.floor));
    button.classList.toggle('selected', active);
    button.setAttribute('aria-pressed', String(active));
  }
  const phrases = [];
  for (const direction of ['up', 'down']) {
    const floors = [...selected[direction]].sort((first, second) => first - second);
    if (floors.length) phrases.push(`${direction === 'up' ? '上行' : '下行'} ${describe(floors)}`);
  }
  byId('selection').textContent = phrases.join(' / ') || '尚未选择楼层';
  byId('masks').textContent = ['up', 'down'].map((direction) => `${direction.toUpperCase()} ${maskFor(direction).toString(16).padStart(2, '0').toUpperCase()}`).join(' / ');
  const blocked = sending || !latest?.connected || latest.busy || latest.alarm || latest.vio_alarm || !phrases.length;
  byId('send-short').disabled = Boolean(blocked);
  byId('send-long').disabled = Boolean(blocked);
}

function render(snapshot) {
  latest = snapshot;
  const connected = Boolean(snapshot.connected);
  byId('connection').textContent = connected ? '● VIO 已连接' : '○ VIO 未连接';
  byId('connection').classList.toggle('offline', !connected);
  const notice = byId('notice');
  notice.className = 'notice' + (connected ? (snapshot.alarm || snapshot.bridge_error ? ' error' : ' ok') : '');
  notice.textContent = !connected ? (snapshot.error || '无法读取硬件状态') : snapshot.bridge_error ? `按钮释放失败：${snapshot.bridge_error}。请检查连接并手动将 VIO 外呼回零。` : snapshot.alarm ? '报警已锁存：电梯动作冻结。先释放 VIO 报警输入，再在板上按 K2+K1 解除。' : '硬件状态实时读取中。金色为待停楼层，亮色为当前楼层；可多选外呼一次发送。';
  if (!setupTouched) byId('setup').hidden = connected;
  byId('sample-time').textContent = connected ? `最近读取 ${new Date(snapshot.sampled_at * 1000).toLocaleTimeString('zh-CN', { hour12: false })} · 500 ms 刷新` : '硬件读数不可用';
  for (let car = 0; car < 2; car++) {
    const card = byId(`lift-${car}`);
    card.classList.toggle('stale', !connected);
    card.querySelector('.state').classList.toggle('offline', !connected || Boolean(snapshot.alarm));
    card.querySelector('.state').textContent = connected ? (snapshot.alarm ? '报警冻结' : ['待命 / 决策', '移动中', '正在开门', '开门停留', '正在关门'][snapshot.lifts[car].state] || '未知状态') : '读数不可用';
    if (!connected) {
      const track = card.querySelector('.floor-track');
      if (!track.children.length) for (let floor = 1; floor <= 8; floor++) {
        const cell = document.createElement('span');
        cell.className = 'floor-cell';
        cell.textContent = floor;
        track.append(cell);
      }
      continue;
    }
    const lift = snapshot.lifts[car];
    card.querySelector('.floor-number').textContent = lift.floor.toString().padStart(2, '0');
    card.querySelector('.direction').textContent = snapshot.alarm ? 'E 报警' : ['— 空闲', '↑ 上行服务', '↓ 下行服务'][lift.direction];
    const track = card.querySelector('.floor-track');
    track.replaceChildren();
    for (let floor = 1; floor <= 8; floor++) {
      const cell = document.createElement('span');
      cell.className = 'floor-cell';
      cell.textContent = floor;
      if (lift.pending & (1 << (floor - 1))) cell.classList.add('pending');
      if (lift.floor === floor) {
        cell.classList.add('current');
        if (lift.state === 1 && !snapshot.alarm) cell.classList.add('moving');
      }
      track.append(cell);
    }
    card.querySelector('.pending-summary').textContent = describe(floorList(lift.pending));
    card.querySelector('.source-summary').textContent = `内选 ${describe(floorList(lift.cabin))}　上行 ${describe(floorList(lift.up))}　下行 ${describe(floorList(lift.down))}`;
  }
  for (const [name, active] of [['alarm-state', snapshot.alarm], ['vio-alarm-state', snapshot.vio_alarm], ['ghost-state', snapshot.ghost]]) {
    byId(name).textContent = connected ? (active ? '已触发' : '正常 / 未触发') : '—';
    byId(name).classList.toggle('active', connected && Boolean(active));
  }
  for (const name of ['alarm-on', 'alarm-off', 'release']) byId(name).disabled = !connected || sending;
  byId('gesture-status').textContent = connected && snapshot.busy ? `按钮操作进行中，约 ${(snapshot.remaining_ms / 1000).toFixed(1)} 秒后自动释放 / 完成。` : '登记：按住 150 ms 后自动释放；取消：按住 3.5 秒后自动释放。';
  renderSelection();
}

function log(message, failed = false) {
  if (!hasLog) { byId('log').replaceChildren(); hasLog = true; }
  const item = document.createElement('li');
  if (failed) item.className = 'failed';
  const stamp = document.createElement('time');
  stamp.textContent = new Date().toLocaleTimeString('zh-CN', { hour12: false });
  item.append(stamp, document.createTextNode(message));
  byId('log').prepend(item);
  while (byId('log').children.length > 30) byId('log').lastElementChild.remove();
}

async function send(path, body, label) {
  if (sending) return;
  sending = true;
  render(latest || { connected: false });
  try {
    const response = await fetch(path, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body), signal: AbortSignal.timeout(6000) });
    const snapshot = await response.json();
    if (!response.ok) throw new Error(snapshot.error || '操作失败');
    render(snapshot);
    log(label);
  } catch (error) { log(error.message, true); }
  finally { sending = false; render(latest || { connected: false }); }
}

byId('clear-selection').addEventListener('click', () => { selected.up.clear(); selected.down.clear(); renderSelection(); });
byId('setup-toggle').addEventListener('click', () => { setupTouched = true; byId('setup').hidden = !byId('setup').hidden; });
for (const gesture of ['short', 'long']) byId(`send-${gesture}`).addEventListener('click', () => {
  const label = `${gesture === 'short' ? '登记' : '取消'}：${byId('selection').textContent}（自动按下 / 释放）`;
  send('/api/press', { up: [...selected.up], down: [...selected.down], gesture }, label);
});
byId('alarm-on').addEventListener('click', () => send('/api/alarm', { active: true }, '已提交 VIO 报警输入 = 1'));
byId('alarm-off').addEventListener('click', () => send('/api/alarm', { active: false }, '已释放 VIO 报警输入；锁存仍需 K2+K1 解除'));
byId('release').addEventListener('click', () => send('/api/release', {}, '已释放全部 VIO 外呼按钮；未满阈值可能产生短按'));

async function poll() {
  if (!sending) {
    try {
      const response = await fetch('/api/status', { cache: 'no-store', signal: AbortSignal.timeout(5000) });
      if (!response.ok) throw new Error('本地服务读取失败');
      render(await response.json());
    } catch (error) { render({ connected: false, error: error.message }); }
  }
  window.setTimeout(poll, 500);
}
renderSelection();
poll();
