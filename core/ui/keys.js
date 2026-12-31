// Shortcuts with Alt, the same on every page of InitDev.
// Left out on purpose, because browsers or Windows programs use them: E, F, D, G, Home, Left, Right, Space, Enter, F4,
// B, H, S, T and V (menus of Firefox), R (graphics drivers) and Z (Vietnamese keyboards).
const keyWords = {
  en: { title: 'Keyboard shortcuts', home: 'Home page', mail: 'Mail', db: 'Databases', log: 'Logs', find: 'Search', lang: 'Change the language', help: 'This list', up: 'Previous in the left column', down: 'Next in the left column', next: 'Next', prev: 'Previous', left: 'Previous tab', right: 'Next tab' },
  vi: { title: 'Phím tắt', home: 'Trang chủ', mail: 'Mail', db: 'Database', log: 'Log', find: 'Tìm kiếm', lang: 'Đổi ngôn ngữ', help: 'Bảng phím tắt này', up: 'Mục trước ở cột trái', down: 'Mục sau ở cột trái', next: 'Mục tiếp theo', prev: 'Mục trước đó', left: 'Tab trước', right: 'Tab sau' }
}
// "about" says which pages have a name and which editor there is. The pages in PHP bring it along, the home page asks for it.
if (typeof about === 'undefined') window.about = { pages: [], port: 80, editor: '' }
// The address of a page: its own name when it has one, otherwise http://localhost/<page>/
function pageUrl(page) {
  const p = location.port ? ':' + location.port : ''
  if (location.hostname.endsWith('.test') && about.pages.includes(page)) return location.protocol + '//' + page + '.test' + p + '/'
  const at = location.protocol === 'https:' ? (about.port === 80 ? '' : ':' + about.port) : p
  return 'http://localhost' + at + (page === 'initdev' ? '/' : '/' + page + '/')
}
// A link that opens a file or a folder in the editor found on this computer, or null
function editorUrl(path, line) {
  if (!about.editor || !path) return null
  const file = encodeURI(path.replace(/\\/g, '/').replace(/^\//, '')).replace(/[?#]/g, encodeURIComponent)
  if (about.editor === 'phpstorm') return 'phpstorm://open?file=' + encodeURIComponent(path.replace(/\\/g, '/')) + (line ? '&line=' + line : '')
  return about.editor + '://file/' + file + (line ? ':' + line : '')
}
const editorName = () => ({ vscode: 'VS Code', cursor: 'Cursor', windsurf: 'Windsurf', phpstorm: 'PhpStorm' })[about.editor] || ''

const keyTable = new Map()
const keyName = code => 'Alt+' + (code.replace(/^(Key|Digit)/, '').replace('ArrowUp', '↑').replace('ArrowDown', '↓').replace('Slash', '/').replace('Comma', ',').replace('Period', '.').replace('BracketLeft', '[').replace('BracketRight', ']'))
// keys({ KeyN: ['label in words', action] }, getLang). A label is a word of keyWords or a function that returns text.
function keys(map, getLang) {
  const step = by => {   // the left column
    const l = [...document.querySelectorAll('nav [data-key]')], i = l.findIndex(b => b.hasAttribute('aria-current'))
    const b = l[(i + by + l.length) % l.length]; if (b) { b.click(); b.scrollIntoView({ block: 'nearest' }) }
  }
  const go = page => () => { const u = pageUrl(page); if (!location.href.startsWith(u) || page === 'initdev' && location.pathname !== '/') location.href = u }
  const base = {
    Digit1: ['home', go('initdev')], Digit2: ['mail', go('mail')], Digit3: ['db', go('db')], Digit4: ['log', go('log')],
    KeyQ: ['find', () => { const f = document.getElementById('find'); f.focus(); f.select() }],
    ...(document.querySelector('nav') ? { ArrowUp: ['up', () => step(-1)], ArrowDown: ['down', () => step(1)] } : {}),
    ...map,
    KeyL: ['lang', () => document.querySelector('[data-lang][aria-pressed=false]').click()], Slash: ['help', showKeys]
  }
  const text = k => typeof k === 'function' ? k() : keyWords[getLang()][k]
  for (const [code, v] of Object.entries(base)) keyTable.set(code, v)
  const box = document.createElement('dialog'); box.id = 'keys'; document.body.append(box)
  box.onclick = e => { if (e.target === box) box.close() }
  function showKeys() {
    if (box.open) return box.close()
    const h = document.createElement('h2'), s = document.createElement('section')
    h.textContent = keyWords[getLang()].title
    for (const [code, [label]] of keyTable) {
      const p = document.createElement('p'), k = document.createElement('kbd'); k.textContent = keyName(code); p.append(text(label), k); s.append(p)
    }
    box.replaceChildren(h, s); box.showModal()
  }
  document.querySelectorAll('[data-keys]').forEach(b => { b.onclick = showKeys })
  addEventListener('keydown', e => {
    if (!e.altKey || e.ctrlKey || e.metaKey || e.shiftKey) return
    const k = keyTable.get(e.code)
    // An open list keeps its own arrow keys
    if (!k || (e.code.startsWith('Arrow') && document.activeElement?.tagName === 'SELECT')) return
    e.preventDefault()
    const open = document.querySelector('dialog[open]')
    if (open && e.code !== 'Slash' && !/^Digit/.test(e.code) && !open.contains(document.activeElement?.closest?.('[data-altkeys]'))) return
    if (!e.repeat || /^(Arrow|KeyJ|KeyK)/.test(e.code)) k[1]()
  })
}
// Marks a button with its shortcut
const withKey = (b, code) => { b.setAttribute('aria-keyshortcuts', keyName(code)); b.title = (b.title ? b.title + ' ' : '') + '(' + keyName(code) + ')'; return b }
