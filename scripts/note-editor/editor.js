import { Editor, Extension, InputRule } from '@tiptap/core'
import StarterKit from '@tiptap/starter-kit'
import TaskList from '@tiptap/extension-task-list'
import TaskItem from '@tiptap/extension-task-item'
import { Table, TableRow, TableCell, TableHeader } from '@tiptap/extension-table'
import { Markdown } from '@tiptap/markdown'

const send = value => window.webkit.messageHandlers.note.postMessage(value)
let editor
let slash = null
let chosen = 0
const tools = document.querySelector('#table-tools')
const commands = [
  ['Text', '¶', e => e.setParagraph()],
  ...[1, 2, 3, 4, 5, 6].map(level => ['Heading ' + level, 'H' + level, e => e.toggleHeading({ level })]),
  ['To-do list', '☑', e => e.toggleTaskList()],
  ['Bulleted list', '•', e => e.toggleBulletList()],
  ['Numbered list', '1.', e => e.toggleOrderedList()],
  ['Block quote', '❝', e => e.toggleBlockquote()],
  ['Code block', '⌘', e => e.toggleCodeBlock()],
  ['Table', '▦', e => e.insertTable({ rows: 3, cols: 3, withHeaderRow: false })],
  ['Divider', '―', e => e.setHorizontalRule()],
]
let matches = []
function closeMenu() {
  if (slash) send({ type: 'menu', visible: false })
  slash = null
}
function runSlash(index) {
  if (!slash || !matches[index]) return
  const range = slash
  const command = matches[index][2]
  closeMenu()
  const chain = editor.chain().focus().deleteRange(range)
  command(chain).run()
}
function updateMenu() {
  if (!editor || !editor.isFocused || !editor.state.selection.empty) return closeMenu()
  const { from, $from } = editor.state.selection
  const before = $from.parent.textBetween(0, $from.parentOffset, '\n', '\uFFFC')
  const match = /(?:^|\s)\/([^\s/]*)$/.exec(before)
  if (!match || $from.parent.type.name !== 'paragraph') return closeMenu()
  const next = { from: from - match[1].length - 1, to: from }
  if (!slash || slash.from !== next.from) chosen = 0
  slash = next
  matches = commands.filter(([label]) => label.toLowerCase().includes(match[1].toLowerCase()))
  if (!matches.length) return closeMenu()
  chosen = Math.min(chosen, matches.length - 1)
  const rect = editor.view.coordsAtPos(slash.from)
  const height = Math.min(matches.length * 24 + 12, 260)
  const x = Math.max(8, Math.min(rect.left, innerWidth - 238))
  const y = Math.max(8, Math.min(rect.bottom + 5, innerHeight - height - 8))
  send({ type: 'menu', visible: true, x, y, labels: matches.map(item => item[0]), selected: chosen })
}
function state() {
  if (!editor) return
  const active = ['bold', 'italic', 'strike', 'code', 'blockquote', 'bulletList', 'orderedList', 'taskList', 'codeBlock', 'table'].filter(n => editor.isActive(n))
  if (editor.isActive('paragraph')) active.push('body')
  for (let level = 1; level <= 6; level++) if (editor.isActive('heading', { level })) active.push('h' + level)
  send({ type: 'state', active })
}
function changed() {
  send({ type: 'doc', doc: JSON.stringify(editor.getJSON()), text: editor.getText({ blockSeparator: '\n' }), html: editor.getHTML() })
  state()
}
const Shortcuts = Extension.create({
  name: 'yabNoteShortcuts',
  addInputRules() {
    return [new InputRule({
      find: /^\[\s?\]\s$/,
      handler: ({ range, chain }) => { chain().deleteRange(range).toggleTaskList().run() },
    })]
  },
  addKeyboardShortcuts() {
    return {
      'Mod-Shift-x': () => this.editor.commands.toggleStrike(),
      'Mod-Alt-0': () => this.editor.commands.setParagraph(),
      'Mod-Shift-9': () => this.editor.commands.toggleTaskList(),
      'Backspace': () => {
        const { empty, $from } = this.editor.state.selection
        return empty && $from.parent.type.name === 'heading' && $from.parent.attrs.level === 1 &&
          $from.parentOffset === 0 ? this.editor.commands.setParagraph() : false
      },
    }
  },
})
window.yabNote = {
  init(initial, dark) {
    document.documentElement.dataset.theme = dark ? 'dark' : 'light'
    editor = new Editor({
      element: document.querySelector('#editor'),
      extensions: [
        StarterKit.configure({ heading: { levels: [1, 2, 3, 4, 5, 6] }, link: { openOnClick: false } }),
        TaskList, TaskItem.configure({ nested: true }),
        Table.configure({ resizable: true, lastColumnResizable: true }), TableRow, TableCell, TableHeader,
        Markdown, Shortcuts,
      ],
      content: initial.doc ? JSON.parse(initial.doc) : initial.html || initial.text ||
        { type: 'doc', content: [{ type: 'heading', attrs: { level: 1 } }] },
      ...(initial.doc || initial.html || !initial.text ? {} : { contentType: 'markdown' }),
      editorProps: {
        attributes: { 'aria-label': 'Note content', spellcheck: 'true' },
        handleKeyDown(view, event) {
          if (!slash) return false
          if (event.key === 'Escape') { closeMenu(); return true }
          if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
            chosen = (chosen + (event.key === 'ArrowDown' ? 1 : matches.length - 1)) % matches.length
            updateMenu()
            return true
          }
          if (event.key === 'Enter') { runSlash(chosen); return true }
          return false
        },
        handleDOMEvents: { click(view, event) {
          if (event.target.closest('a')) { event.preventDefault(); return true }
          return false
        }, paste(view, event) {
          const data = event.clipboardData
          const plain = data?.getData('text/plain')
          if (!plain || data.getData('text/html') || !/^(?:#{1,6} |[-*+] |\d+\. |> )|\*\*|~~/m.test(plain)) return false
          event.preventDefault()
          editor.commands.insertContent(plain, { contentType: 'markdown' })
          return true
        } },
      },
      onUpdate() { changed(); updateMenu() },
      onTransaction() { state() },
      onSelectionUpdate() { state(); updateMenu() },
      onBlur() { setTimeout(() => { if (!editor?.isFocused) closeMenu() }, 150) },
    })
    state()
    send({ type: 'ready' })
  },
  theme(dark) { document.documentElement.dataset.theme = dark ? 'dark' : 'light' },
  focus() { editor?.commands.focus() },
  exportMarkdown(action) { if (editor) send({ type: 'markdown', action, text: editor.getMarkdown() }) },
  choose(index) { runSlash(index) },
  run(action, value) {
    if (!editor) return
    const chain = editor.chain().focus()
    switch (action) {
      case 'bold': chain.toggleBold().run(); break
      case 'italic': chain.toggleItalic().run(); break
      case 'strike': chain.toggleStrike().run(); break
      case 'h': value ? chain.toggleHeading({ level: value }).run() : chain.setParagraph().run(); break
      case 'bullet': chain.toggleBulletList().run(); break
      case 'number': chain.toggleOrderedList().run(); break
      case 'check': chain.toggleTaskList().run(); break
      case 'quote': chain.toggleBlockquote().run(); break
      case 'table': chain.insertTable({ rows: 3, cols: 3, withHeaderRow: false }).run(); break
      case 'row': chain.addRowAfter().run(); break
      case 'column': chain.addColumnAfter().run(); break
      case 'deleteRow': chain.deleteRow().run(); break
      case 'deleteColumn': chain.deleteColumn().run(); break
      case 'deleteTable': chain.deleteTable().run(); break
    }
  },
}
let hoveredTable = null
let hideTable
function placeTableTools() {
  if (!hoveredTable?.isConnected) { tools.hidden = true; return }
  const rect = hoveredTable.getBoundingClientRect()
  if (rect.bottom < 0 || rect.top > innerHeight) { tools.hidden = true; return }
  const row = tools.querySelector('[data-action="row"]')
  const col = tools.querySelector('[data-action="column"]')
  Object.assign(row.style, { left: rect.left + 'px', top: Math.min(innerHeight - 18, rect.bottom + 3) + 'px', width: rect.width + 'px' })
  Object.assign(col.style, { left: Math.min(innerWidth - 18, rect.right + 3) + 'px', top: Math.max(0, rect.top) + 'px', height: Math.min(rect.height, innerHeight - Math.max(0, rect.top)) + 'px' })
  tools.hidden = false
}
document.addEventListener('pointermove', event => {
  const table = event.target.closest?.('.tiptap table')
  if (table) {
    clearTimeout(hideTable)
    hoveredTable = table
    placeTableTools()
  } else if (tools.contains(event.target)) {
    clearTimeout(hideTable)
  } else {
    clearTimeout(hideTable)
    hideTable = setTimeout(() => { tools.hidden = true; hoveredTable = null }, 180)
  }
}, { passive: true })
window.addEventListener('scroll', placeTableTools, true)
window.addEventListener('resize', placeTableTools)
for (const button of tools.querySelectorAll('button')) {
  button.onmousedown = event => {
    event.preventDefault()
    if (!editor || !hoveredTable) return
    const rows = hoveredTable.rows
    const cell = button.dataset.action === 'row'
      ? rows[rows.length - 1]?.cells[0] : rows[0]?.cells[rows[0].cells.length - 1]
    if (!cell) return
    const pos = editor.view.posAtDOM(cell, 0)
    const chain = editor.chain().focus().setTextSelection(pos + 1)
    if (button.dataset.action === 'row') chain.addRowAfter().run()
    else chain.addColumnAfter().run()
    requestAnimationFrame(placeTableTools)
  }
}
document.addEventListener('contextmenu', event => {
  const cell = event.target.closest?.('.tiptap td, .tiptap th')
  if (!cell || !editor) return
  event.preventDefault()
  editor.commands.setTextSelection(editor.view.posAtDOM(cell, 0) + 1)
  const popup = document.querySelector('#table-context')
  Object.assign(popup.style, { left: Math.min(event.clientX, innerWidth - 170) + 'px', top: Math.min(event.clientY, innerHeight - 105) + 'px' })
  popup.hidden = false
})
const popup = document.querySelector('#table-context')
popup.querySelectorAll('button').forEach(button => {
  button.onmousedown = event => {
    event.preventDefault()
    window.yabNote.run(button.dataset.action)
    popup.hidden = true
  }
})
document.addEventListener('mousedown', event => { if (!popup.contains(event.target)) popup.hidden = true })
document.addEventListener('keydown', event => { if (event.key === 'Escape') popup.hidden = true })
