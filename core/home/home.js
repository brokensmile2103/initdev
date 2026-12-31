const $ = id => document.getElementById(id)
const all = q => [...document.querySelectorAll(q)]
const el = (tag, cls, ...kids) => { const e = document.createElement(tag); if (cls) e.className = cls; e.append(...kids.flat().filter(k => k != null && k !== false)); return e }
const link = (cls, text, href) => Object.assign(el('a', cls, text), { href })
const button = (cls, text, act) => { const b = el('button', cls, text); b.type = 'button'; b.onclick = act; return b }

// ---------------------------------------------------------------- languages

const words = {
  en: {
    about: 'Lightweight local web development for Windows', mail: 'Email your sites send', db: 'Tables, changes, slow queries', log: 'Errors of all sites', docs: 'Documentation', docsAbout: 'Guides and every command',
    sites: 'Sites', find: 'Filter sites', sync: 'Refresh list', syncHow: 'Pick up folders added to or removed from www', add: 'Add site', keys: 'Shortcuts',
    wordpress: 'WordPress', laravel: 'Laravel', php: 'PHP', static: 'HTML', node: 'Node.js', app: 'App', port: 'Port',
    admin: 'Admin', dbLink: 'Database', logLink: 'Logs', errors: n => n === 1 ? '1 error' : n + ' errors', edit: 'Settings', unread: n => n + ' unread',
    first: 'No sites yet', firstHow: 'Add one here, or copy a project into the www folder and refresh the list.', noMatch: 'No site matches this filter',
    kind: 'Type', name: 'Name', nameHelp: 'Lowercase letters, digits and hyphens.', willBe: n => 'Opens at http://' + n + '.test', locale: 'Language', withDb: 'Create a database', redis: 'Use Redis for the cache',
    kindHelp: { wordpress: 'Downloads WordPress and creates its database. Log in with admin / admin.', laravel: 'Downloads Laravel and creates its database. This can take a few minutes.', php: 'An empty folder in www with an index.php.', app: 'Gives a .test address to an app that you start yourself on this port, such as Node.js or Python.' },
    create: 'Create', cancel: 'Cancel', close: 'Close', save: 'Change', folder: 'Folder', address: 'Address', phpOf: 'PHP version', openIn: () => 'Open in ' + editorName(), copy: 'Copy path', copied: 'Copied', none: 'None',
    remove: 'Remove site', removeYes: 'Remove', removeHow: 'The folder moves to backup, so you can still get it back. A folder outside www is not touched, only the link to it is removed.', dbToo: d => 'Remove the database ' + d + ' too. A copy is exported to backup.',
    bad: { name: 'Use lowercase letters, digits and hyphens, for example my-shop.', taken: 'This name is already in use, or the folder with this name is not empty.', port: 'The port must be a number from 1 to 65535.', busy: 'Another task is still running. Wait until it has finished.', gone: 'This site no longer exists. Refresh the list.', php: 'This PHP version is not installed.', off: 'InitDev does not answer. Start it with dev start.', other: 'That did not work. See the InitDev log.' },
    doing: { create: n => 'Creating ' + n, 'use-php': n => 'Changing the PHP version of ' + n, remove: n => 'Removing ' + n, sync: () => 'Refreshing the list' },
    ended: { create: n => n + ' is ready', 'use-php': n => n + ' uses the new PHP version', remove: n => n + ' was removed', sync: () => 'The list is up to date' }, failed: 'That did not work',
    wait: 'You can close this window, the task goes on.', uac: 'Windows asks for administrator rights to add the address. If you do not see the question, look for a flashing icon in the taskbar.', login: 'Log in with admin / admin.', failHow: 'The last lines below say why.', cleanUp: 'Remove what was created', openSite: 'Open the site', openAdmin: 'Log in',
    notReady: 'The .test address is not known to Windows yet', someNotReady: n => n === 1 ? '1 address is not known to Windows yet, so it does not open.' : n + ' addresses are not known to Windows yet, so they do not open.', addThem: 'Add now', uacHow: 'Windows did not allow the change to the hosts file. Run this in PowerShell and accept the question:',
    working: n => 'Working on it: ' + n, show: 'Show', off: 'InitDev does not answer. Start it with dev start.',
    kNew: 'Add a site', kNext: 'Next site', kPrev: 'Previous site', kOpen: 'Open the selected site', kAdmin: 'WordPress admin of the selected site', kEdit: 'Settings of the selected site', kSync: 'Refresh the list', kLogs: 'Logs of the selected site', kData: 'Database of the selected site'
  },
  vi: {
    about: 'Môi trường lập trình web gọn nhẹ cho Windows', mail: 'Email các dự án gửi đi', db: 'Bảng, thay đổi, query chậm', log: 'Lỗi của mọi dự án', docs: 'Tài liệu', docsAbout: 'Hướng dẫn và toàn bộ lệnh',
    sites: 'Dự án', find: 'Lọc dự án', sync: 'Cập nhật danh sách', syncHow: 'Nhận thư mục vừa thêm vào hoặc xóa khỏi www', add: 'Thêm dự án', keys: 'Phím tắt',
    wordpress: 'WordPress', laravel: 'Laravel', php: 'PHP', static: 'HTML', node: 'Node.js', app: 'App', port: 'Cổng',
    admin: 'Quản trị', dbLink: 'Database', logLink: 'Log', errors: n => n + ' lỗi', edit: 'Thiết lập', unread: n => n + ' thư chưa đọc',
    first: 'Chưa có dự án nào', firstHow: 'Thêm dự án tại đây, hoặc copy dự án vào thư mục www rồi cập nhật danh sách.', noMatch: 'Không có dự án nào khớp',
    kind: 'Loại dự án', name: 'Tên dự án', nameHelp: 'Chữ thường không dấu, chữ số và dấu gạch ngang.', willBe: n => 'Địa chỉ: http://' + n + '.test', locale: 'Ngôn ngữ', withDb: 'Tạo database', redis: 'Dùng Redis làm cache',
    kindHelp: { wordpress: 'Tải WordPress và tạo sẵn database. Đăng nhập bằng admin / admin.', laravel: 'Tải Laravel và tạo sẵn database. Có thể mất vài phút.', php: 'Tạo thư mục trống trong www, có sẵn file index.php.', app: 'Gắn địa chỉ .test cho app bạn tự chạy ở cổng này, như Node.js hoặc Python.' },
    create: 'Tạo dự án', cancel: 'Hủy', close: 'Đóng', save: 'Đổi', folder: 'Thư mục', address: 'Địa chỉ', phpOf: 'Phiên bản PHP', openIn: () => 'Mở bằng ' + editorName(), copy: 'Copy đường dẫn', copied: 'Đã copy', none: 'Không có',
    remove: 'Xóa dự án', removeYes: 'Xóa', removeHow: 'Thư mục được chuyển vào backup nên vẫn lấy lại được. Nếu thư mục nằm ngoài www thì chỉ gỡ liên kết, không đụng tới file.', dbToo: d => 'Xóa cả database ' + d + '. Có xuất một bản vào backup.',
    bad: { name: 'Chỉ dùng chữ thường không dấu, chữ số và dấu gạch ngang, ví dụ my-shop.', taken: 'Tên này đã được dùng, hoặc thư mục cùng tên không trống.', port: 'Cổng phải là số từ 1 đến 65535.', busy: 'Đang có việc khác chạy. Hãy chờ việc đó xong.', gone: 'Dự án này không còn nữa. Hãy cập nhật danh sách.', php: 'Phiên bản PHP này chưa được cài.', off: 'InitDev không phản hồi. Khởi động bằng dev start.', other: 'Không thực hiện được. Hãy xem log của InitDev.' },
    doing: { create: n => 'Đang tạo ' + n, 'use-php': n => 'Đang đổi phiên bản PHP của ' + n, remove: n => 'Đang xóa ' + n, sync: () => 'Đang cập nhật danh sách' },
    ended: { create: n => n + ' đã sẵn sàng', 'use-php': n => n + ' đã dùng phiên bản PHP mới', remove: n => 'Đã xóa ' + n, sync: () => 'Đã cập nhật danh sách' }, failed: 'Chưa thực hiện được',
    wait: 'Bạn có thể đóng cửa sổ này, công việc vẫn tiếp tục.', uac: 'Windows sẽ hỏi quyền quản trị để thêm địa chỉ. Nếu chưa thấy câu hỏi, hãy tìm biểu tượng nhấp nháy trên thanh taskbar.', login: 'Đăng nhập bằng admin / admin.', failHow: 'Nguyên nhân nằm ở những dòng cuối bên dưới.', cleanUp: 'Xóa phần đã tạo', openSite: 'Mở dự án', openAdmin: 'Đăng nhập',
    notReady: 'Windows chưa nhận địa chỉ .test này', someNotReady: n => n + ' địa chỉ chưa được thêm vào Windows nên chưa mở được.', addThem: 'Thêm ngay', uacHow: 'Windows chưa cho phép sửa file hosts. Hãy chạy lệnh này trong PowerShell rồi đồng ý khi được hỏi:',
    working: n => n, show: 'Xem', off: 'InitDev không phản hồi. Khởi động bằng dev start.',
    kNew: 'Thêm dự án', kNext: 'Dự án tiếp theo', kPrev: 'Dự án trước đó', kOpen: 'Mở dự án đang chọn', kAdmin: 'Quản trị WordPress của dự án đang chọn', kEdit: 'Thiết lập dự án đang chọn', kSync: 'Cập nhật danh sách', kLogs: 'Log của dự án đang chọn', kData: 'Database của dự án đang chọn'
  }
}
let lang = (navigator.languages || [navigator.language]).map(l => l.slice(0, 2).toLowerCase()).find(l => words[l]) || 'en'
try { const l = localStorage.getItem('lang'); if (words[l]) lang = l } catch (e) {}
const t = k => words[lang][k]
// Languages of WordPress, by their own names
const locales = [['en_US', 'English'], ['vi', 'Tiếng Việt'], ['de_DE', 'Deutsch'], ['es_ES', 'Español'], ['fr_FR', 'Français'], ['id_ID', 'Bahasa Indonesia'], ['it_IT', 'Italiano'], ['ja', '日本語'], ['ko_KR', '한국어'], ['nl_NL', 'Nederlands'], ['pl_PL', 'Polski'], ['pt_BR', 'Português do Brasil'], ['ru_RU', 'Русский'], ['th', 'ไทย'], ['tr_TR', 'Türkçe'], ['zh_CN', '简体中文'], ['zh_TW', '繁體中文']]

// ---------------------------------------------------------------- server

async function ask(what, data = {}) {
  let r
  try { r = await fetch('/api', { method: 'POST', headers: { 'X-InitDev': '1' }, body: new URLSearchParams({ do: what, offset: -new Date().getTimezoneOffset(), ...data }) }) } catch (e) { throw 'off' }
  let d = null
  try { d = await r.json() } catch (e) {}
  if (!r.ok || !d) throw d && d.error || (r.status >= 500 ? 'off' : 'other')
  return d
}
const why = e => t('bad')[e] || t('bad').other

// ---------------------------------------------------------------- the list

let data = null, counts = null, chosen = null, job = null
const hasPhp = s => ['wordpress', 'laravel', 'php'].includes(s.type)
const rows = () => { const q = $('find').value.trim().toLowerCase(); return data ? data.sites.filter(s => !q || (s.name + ' ' + s.type + ' ' + (s.php || '')).toLowerCase().includes(q)) : [] }
const site = name => data && data.sites.find(s => s.name === name)
const dbUrl = s => pageUrl('db') + '#/db/' + encodeURIComponent(s.db)
const logUrl = s => pageUrl('log') + '#/site/' + encodeURIComponent(s.name)
const adminUrl = s => s.url + '/wp-admin/'

function draw() {
  $('version').textContent = data ? ' · InitDev ' + data.info.version : ''
  for (const p of ['mail', 'db', 'log']) { const u = data ? pageUrl(p) : '/' + p + '/'; $(p).href = u; $(p).querySelector('b').textContent = u.includes('.test') ? p + '.test' : 'localhost/' + p }
  const badge = (id, n, title) => { const c = $(id).querySelector('.count'); c.hidden = !n; c.textContent = n; c.title = n ? title : '' }
  const errs = counts ? Object.values(counts.errors).reduce((a, b) => a + b, 0) + counts.other : 0
  badge('mail', counts && counts.mail, counts && t('unread')(counts.mail)); badge('log', errs, t('errors')(errs))
  const l = rows()
  if (!l.some(s => s.name === chosen)) chosen = null
  $('list').replaceChildren(...l.map(s => {
    const n = counts && counts.errors[s.name]
    const a = link('', s.name, s.url); a.target = '_blank'; a.dataset.site = s.name
    const li = el('li', s.name === chosen ? 'on' : '', el('div', 'name', a, !s.ready && el('small', '', t('notReady'))),
      el('div', 'kind', t(s.type) + (hasPhp(s) && s.php ? (s.type === 'php' ? ' ' : ', PHP ') + s.php : s.port ? ', ' + t('port').toLowerCase() + ' ' + s.port : '')),
      el('div', 'links', s.type === 'wordpress' && Object.assign(link('', t('admin'), adminUrl(s)), { target: '_blank' }), s.db && link('', t('dbLink'), dbUrl(s)),
        link(n ? 'bad' : '', n ? t('errors')(n) : t('logLink'), logUrl(s)), button('', t('edit'), () => openSite(s.name))))
    li.dataset.name = s.name
    return li
  }))
  if (data && !l.length) $('list').append(el('li', 'none', data.sites.length ? t('noMatch') : [el('b', '', t('first')), t('firstHow'), el('br'), button('btn main', t('add'), openNew)]))
  $('list').hidden = !data
  const lost = data ? data.sites.filter(s => !s.ready).length + (data.pagesReady ? 0 : 1) : 0, running = job && job.code === null
  const note = running ? el('div', '', el('span', '', t('doing')[kindOf(job)](job.name)), button('btn', t('show'), () => showJob()))
    : lost ? el('div', '', el('span', '', t('someNotReady')(lost)), button('btn', t('addThem'), () => start({ what: 'sync' }))) : ''
  $('notice').replaceChildren(note)
  $('sync').disabled = $('add').disabled = !data || running
}
function select(by) {
  const l = rows(); if (!l.length) return
  const i = l.findIndex(s => s.name === chosen)
  chosen = l[i < 0 ? (by > 0 ? 0 : l.length - 1) : (i + by + l.length) % l.length].name; draw()
  const a = all('#list a[data-site]').find(a => a.dataset.site === chosen); a.focus({ preventScroll: true }); a.closest('li').scrollIntoView({ block: 'nearest' })
}
const withChosen = f => () => { const s = site(chosen) || (rows().length === 1 && rows()[0]); if (s) f(s) }

function learn() { about.pages = data.pagesReady ? data.info.pages : []; about.port = data.info.port; about.editor = data.info.editor }
async function load() {
  try {
    data = await ask('home'); learn()
    const was = job; job = data.job
    draw(); watch()
    if (was && was.code === null && job && job.code !== null) ended()
    ask('counts').then(c => { counts = c; draw() }).catch(() => {})
  } catch (e) { data = null; draw(); $('notice').replaceChildren(el('div', '', el('span', '', t('off')))) }
}

// ---------------------------------------------------------------- jobs

const creates = ['wordpress', 'laravel', 'php', 'app']
const kindOf = j => creates.includes(j.what) ? 'create' : j.what
let timer = null
function watch() {
  clearTimeout(timer); timer = null
  if (job && job.code === null) timer = setTimeout(async () => {
    // Nginx and PHP restart during some tasks, so a missed answer means nothing
    try { const d = await ask('job'); if (d.job) job = d.job } catch (e) {}
    if (job.code !== null) await ended(); else { drawJob(); watch() }
  }, 900)
}
async function ended() {
  const j = job
  try { data = await ask('home'); learn(); job = j; ask('counts').then(c => { counts = c; draw() }).catch(() => {}) } catch (e) {}
  if (j.code === 0 && kindOf(j) === 'create') chosen = j.name
  draw(); drawJob()
  // A short task that went well needs no window
  if ($('job').open && j.code === 0 && ['sync', 'use-php', 'remove'].includes(j.what) && !needsHosts(j)) $('job').close()
}
const needsHosts = j => data && (j.what === 'sync' ? data.sites.some(s => !s.ready) || !data.pagesReady : kindOf(j) === 'create' && !(site(j.name) || {}).ready)
async function start(request) {
  await ask('run', request).catch(e => { if (request.what === 'sync') { $('notice').replaceChildren(el('div', '', el('span', '', why(e)))) } throw e })
  job = { what: request.what, name: request.name || '', code: null, log: '' }
  draw(); showJob(); watch()
}
function showJob() { drawJob(); if (!$('job').open) $('job').showModal() }
function drawJob() {
  if (!job) return
  const running = job.code === null, good = job.code === 0, kind = kindOf(job), s = site(job.name)
  $('jobTitle').textContent = running ? t('doing')[kind](job.name) : good ? t('ended')[kind](job.name) : t('failed')
  const hosts = running && /administrator rights/.test(job.log), blocked = !running && good && needsHosts(job)
  $('jobHow').replaceChildren(...(running ? [hosts ? t('uac') : t('wait')] : !good ? [t('failHow')] : blocked ? [t('uacHow') + ' ', el('code', '', 'dev sync')] : job.what === 'wordpress' ? [t('login')] : []))
  $('jobHow').hidden = !$('jobHow').childNodes.length
  $('busy').hidden = !running
  const p = $('jobLog'), end = p.scrollTop + p.clientHeight > p.scrollHeight - 40
  if (p.textContent !== job.log) { p.textContent = job.log; if (end) p.scrollTop = p.scrollHeight }
  const b = [button('btn', t('close'), () => $('job').close())]
  if (good && kind === 'create' && s && s.ready) {
    if (job.what === 'wordpress') b.push(Object.assign(link('btn', t('openAdmin'), adminUrl(s)), { target: '_blank' }))
    b.push(Object.assign(link('btn main', t('openSite'), s.url), { target: '_blank' }))
  }
  if (!running && !good && ['wordpress', 'laravel', 'php'].includes(job.what) && job.code !== -1) b.unshift(button('btn', t('cleanUp'), () => start({ what: 'remove', name: job.name, db: '1' }).catch(e => { $('jobHow').hidden = false; $('jobHow').textContent = why(e) })))
  if ($('jobEnd').dataset.for !== job.what + job.name + job.code + lang + !!(s && s.ready)) { $('jobEnd').replaceChildren(...b); $('jobEnd').dataset.for = job.what + job.name + job.code + lang + !!(s && s.ready); if (!running && $('job').open) $('jobEnd').lastElementChild.focus() }
}

// ---------------------------------------------------------------- new site

const kind = () => document.querySelector('#kinds input:checked').value
const options = (box, list, value) => { box.replaceChildren(...list.map(([v, n]) => Object.assign(el('option', '', n), { value: v }))); box.value = value }
function drawKinds() {
  const on = document.querySelector('#kinds input:checked')
  const legend = $('kinds').querySelector('legend'), now = on ? on.value : 'wordpress'
  $('kinds').replaceChildren(legend, ...creates.map(k => { const i = Object.assign(el('input'), { type: 'radio', name: 'kind', value: k, checked: k === now }); i.onchange = drawNew; return el('label', '', i, el('span', '', t(k))) }))
}
// "Cửa hàng 2" becomes "cua-hang-2" while typing
const clean = s => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').replace(/[^a-z0-9-]+/g, '-').replace(/^-+/, '')
function drawNew() {
  const k = kind(), n = $('name').value.replace(/-+$/, '')
  all('#new [data-for]').forEach(e => { e.hidden = !e.dataset.for.split(' ').includes(k) })
  $('kindHelp').textContent = t('kindHelp')[k]
  const taken = n && (site(n) || data.info.pages.includes(n))
  $('nameHelp').textContent = taken ? t('bad').taken : n ? t('willBe')(n) : t('nameHelp')
  $('create').disabled = !n || !!taken
}
function openNew() {
  if (!data || job && job.code === null) return
  drawKinds(); document.querySelector('#kinds input').checked = true; $('name').value = ''; $('newErr').hidden = true
  options($('php'), data.info.php.map(v => [v, 'PHP ' + v]), data.info.defaultPhp)
  options($('locale'), locales, $('locale').value || (lang === 'vi' ? 'vi' : 'en_US'))
  drawNew(); $('new').showModal(); $('name').focus()
}
$('name').oninput = e => {
  if (e.isComposing) return
  const i = $('name'), v = clean(i.value)
  if (v !== i.value) { const at = clean(i.value.slice(0, i.selectionStart)).length; i.value = v; i.setSelectionRange(at, at) }
  drawNew()
}
$('name').addEventListener('compositionend', () => { $('name').value = clean($('name').value); drawNew() })
$('new').querySelector('form').onsubmit = async e => {
  e.preventDefault()
  if ($('create').disabled) return
  const k = kind(), r = { what: k, name: $('name').value.replace(/-+$/, '') }
  // The default version is not written down, so that the site follows it later
  if (k !== 'app' && $('php').value !== data.info.defaultPhp) r.php = $('php').value
  if (k === 'wordpress') r.locale = $('locale').value
  if (k === 'app') r.port = $('port').value
  if (k === 'php' && $('withDb').checked) r.db = '1'
  if ((k === 'wordpress' || k === 'laravel') && $('redis').checked) r.redis = '1'
  $('create').disabled = true
  try { await start(r); $('new').close() } catch (x) { $('newErr').textContent = why(x); $('newErr').hidden = false }
  $('create').disabled = false
}

// ---------------------------------------------------------------- one site

let shown = null
function openSite(name) {
  const s = site(name); if (!s) return
  shown = chosen = name; draw()
  $('siteTitle').textContent = name + '.test'; $('siteErr').hidden = true; $('sure').hidden = true; $('askRemove').hidden = false
  const path = s.dir.replace(/\//g, /^[A-Za-z]:/.test(s.dir) ? '\\' : '/'), ed = editorUrl(s.dir)
  const copy = button('', t('copy'), async e => { try { await navigator.clipboard.writeText(path) } catch (x) { const a = Object.assign(el('textarea'), { value: path }); $('site').append(a); a.select(); document.execCommand('copy'); a.remove() } e.target.textContent = t('copied') })
  $('facts').replaceChildren(el('dt', '', t('address')), el('dd', '', Object.assign(link('', s.url, s.url), { target: '_blank' })), ...(s.dir ? [el('dt', '', t('folder')), el('dd', '', path, el('br'), copy, ed && link('', t('openIn')(), ed))] : []),
    el('dt', '', t('dbLink')), el('dd', '', s.db ? link('', s.db, dbUrl(s)) : t('none')))
  $('sitePhp').hidden = !hasPhp(s)
  if (hasPhp(s)) { const l = data.info.php.includes(s.php) ? data.info.php : [s.php, ...data.info.php]; options($('phpOf'), l.map(v => [v, 'PHP ' + v]), s.php); $('savePhp').disabled = true }
  $('removeHow').textContent = t('removeHow'); $('dbToo').hidden = !s.db; $('removeDb').checked = false; $('dbToo').querySelector('span').textContent = s.db ? t('dbToo')(s.db) : ''
  if (!$('site').open) $('site').showModal()
}
const from = async r => { try { await start(r); $('site').close() } catch (e) { $('siteErr').textContent = why(e); $('siteErr').hidden = false } }
$('phpOf').onchange = () => { $('savePhp').disabled = $('phpOf').value === site(shown).php }
$('savePhp').onclick = () => from({ what: 'use-php', name: shown, php: $('phpOf').value })
$('askRemove').onclick = () => { $('sure').hidden = false; $('askRemove').hidden = true; $('noRemove').focus() }
$('noRemove').onclick = () => { $('sure').hidden = true; $('askRemove').hidden = false; $('askRemove').focus() }
$('doRemove').onclick = () => from({ what: 'remove', name: shown, ...($('removeDb').checked ? { db: '1' } : {}) })

// ---------------------------------------------------------------- controls

function translate() {
  document.documentElement.lang = lang
  all('[data-t]').forEach(e => { e.textContent = t(e.dataset.t) })
  all('[data-lang]').forEach(b => b.setAttribute('aria-pressed', b.dataset.lang === lang))
  $('find').placeholder = t('find'); $('find').setAttribute('aria-label', t('find'))
  $('docs').href = 'https://folio.inithtml.com/' + lang + '/initdev'
  $('maker').href = lang === 'vi' ? 'https://inithtml.com' : 'https://en.inithtml.com'
  $('sync').title = t('syncHow'); $('add').title = ''; withKey($('add'), 'KeyN'); withKey($('sync'), 'KeyU')
}
all('[data-lang]').forEach(b => { b.onclick = () => { lang = b.dataset.lang; try { localStorage.setItem('lang', lang) } catch (e) {} translate(); draw(); drawJob(); if ($('new').open) { drawKinds(); drawNew() } } })
all('[data-close]').forEach(b => { b.onclick = () => b.closest('dialog').close() })
all('dialog').forEach(d => d.addEventListener('mousedown', e => { if (e.target === d) d.close() }))
$('add').onclick = openNew
$('sync').onclick = () => start({ what: 'sync' }).catch(() => {})
$('find').oninput = draw
$('list').addEventListener('focusin', e => { const li = e.target.closest('li[data-name]'); if (li && li.dataset.name !== chosen) { chosen = li.dataset.name; all('#list li').forEach(x => x.classList.toggle('on', x === li)) } })
$('find').onkeydown = e => { if (e.key === 'ArrowDown') { e.preventDefault(); select(1) } else if (e.key === 'Enter' && rows().length) window.open((site(chosen) || rows()[0]).url, '_blank') }
addEventListener('keydown', e => {
  if (e.key === '/' && !e.altKey && !e.ctrlKey && !document.querySelector('dialog[open]') && !/^(INPUT|SELECT)$/.test(document.activeElement.tagName)) { e.preventDefault(); $('find').focus() }
})
keys({
  KeyN: [() => t('kNew'), openNew], KeyJ: [() => t('kNext'), () => select(1)], KeyK: [() => t('kPrev'), () => select(-1)],
  KeyO: [() => t('kOpen'), withChosen(s => window.open(s.url, '_blank'))], KeyA: [() => t('kAdmin'), withChosen(s => s.type === 'wordpress' && window.open(adminUrl(s), '_blank'))],
  KeyI: [() => t('kEdit'), withChosen(s => openSite(s.name))], KeyP: [() => t('kData'), withChosen(s => { if (s.db) location.href = dbUrl(s) })], KeyM: [() => t('kLogs'), withChosen(s => { location.href = logUrl(s) })],
  KeyU: [() => t('kSync'), () => { if (!$('sync').disabled) $('sync').click() }]
}, () => lang)
// Coming back to this tab shows what changed meanwhile. Nothing is asked while it is hidden or nothing runs.
document.addEventListener('visibilitychange', () => { if (!document.hidden && !(job && job.code === null)) load() })
translate(); draw(); load()
