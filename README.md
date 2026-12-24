# Doris

Doris is a small native macOS app for to-dos and notes that stays open next to your work.

## Build and install

```bash
./build.sh            # builds "build/Doris.app"
./build.sh --install  # also copies it to /Applications and opens it
```

Needs macOS 13 or later and the Xcode Command Line Tools (`xcode-select --install`).

## Staying open

- The window floats above other apps. The pin button (or ⇧⌘T) turns this on and off.
- The window shows on every Space and next to full-screen apps.
- Closing the window (⌘W) only hides it. The app keeps running in the menu bar (checklist icon).
- **⌃⌥T** shows or hides the window from any app.
- The large button at the top right of the window (or ⇧⌘M) **shrinks Doris to a small icon** in the top-right corner of the screen. The icon floats above other windows and shows how many to-dos are open. Click it (or press ⌃⌥T) to bring the window back where it was; right-click it for Quick Note or Quit. Always on Top keeps whatever setting it had.
- **⌃⌥N** opens a **Quick Note** from any app: a small floating panel for jotting something down without bringing up the main window. The first line becomes the title. **⌘Return** saves it to the Inbox; **Esc** or clicking elsewhere hides it and keeps the draft for next time. It's also in the menu bar icon's menu and under File (⌥⌘N).
- Use the menu bar icon to turn on **Launch at Login** (install to /Applications first) or hide the Dock icon.

## Board (Kanban)

Use the list / board switch in the header (or View → Show as Board, ⌥⌘2) to show the selected folder or label as a board with five columns: **Backlog**, **Blocked**, **In Progress**, **Testing** and **Complete**. Each folder and label remembers whether it's a list or a board; **All** is the master board with every to-do on it.

- Drag cards between columns, or up and down within one. A column lights up when you drag over it.
- **+ Add card** at the foot of a column adds a card there, in the folder or label you're looking at.
- Double-click a card to edit its text. Hover for **×** to move it to the Bin; right-click to move it to another column, change its folder or labels, and more.
- Complete is the same as done: ticking a to-do moves it to Complete, and unticking it puts it back in the column it came from.
- In the list, to-dos that are Blocked, In Progress or Testing show a small coloured label, and right-click → **Stage** moves them between columns.
- Notes aren't on the board. Opening one from the sidebar shows it full width, with a Back button to the board.

## Docking to the side of the screen

The small screen icons in the toolbar dock the window to the right-hand side of the screen, full height (between the menu bar and the Dock), at **a quarter** (⌃⌥⌘4), **a third** (⌃⌥⌘3), **half** (⌃⌥⌘2) or **two thirds** (⌃⌥⌘6) of the screen's width. They're also in the View menu. The icon of the size you're docked at is lit; click it again to put the window back where it was. Moving or resizing the window by hand ends the docking. On a small screen the window won't go narrower than its minimum width.

## Settings

**Doris → Settings…** (⌘,), or Settings… in the menu bar icon's menu, has three tabs:

- **General:** the text size for notes (headings, code and checkboxes scale with it), whether folders and labels open as a list or a board until you switch one yourself, showing completed to-dos, and spelling.
- **Appearance:** the themes (also View → Themes…, ⌥⌘T, or the palette button).
- **AI:** connect Claude or ChatGPT (below).

## Chatting with Claude or ChatGPT about a note

1. In Settings → AI, paste an API key: from Anthropic for Claude (platform.claude.com → API keys) or from OpenAI for ChatGPT (platform.openai.com → API keys; a ChatGPT Plus or Pro subscription doesn't include API access). **Test Connection** checks the key and lists the models it can use. Choose which one to chat with at the top.
2. Open a note and click ✦ in the bar above it (or press ⇧⌘J). A chat panel opens beside the note.
3. Ask about the note, or ask for a change ("tidy this up", "turn it into a checklist"). Changes come back as a card: **Apply** replaces the note's text with the new version, **Undo** puts it back, **Show** previews it, **Copy** copies it. Nothing changes until you click Apply.

The model sees the note's current text, its title and folder each time you send a message, so edits you make in between are included. It can't see pictures. Each note keeps its own chat until you quit Doris (chats aren't saved); ↺ starts a new one.

The note's text and your messages are sent to Anthropic or OpenAI. Keys are stored in your Mac's keychain, not in Doris's data. Because Doris isn't signed with a developer certificate, macOS may ask for your password the first time a rebuilt Doris reads the key; choose **Always Allow**.

Claude uses `claude-opus-5-5` unless you pick another model; ChatGPT uses `gpt-5` unless you pick another.

## Themes

Click the palette button in the header (or View → Themes…, ⌥⌘T) to open the Themes window. Click a theme to apply it straight away; the window stays open so you can try a few. There are 28 themes: 27 dark and one light (Paper). Doris remembers your choice.

The colours of macOS's own controls inside Doris (default buttons, focus rings) follow the theme from the next launch.

## Folders and labels

There are no separate to-do and note sections: any folder can hold both. The sidebar lists **folders**, **labels** and the **Bin**.

- The button at the top left (or ⌃⌘S) collapses the sidebar to a slim strip of icons; hover an icon to see its name. The Folders and Labels headings fold up too.
- Drag the thin bar on the sidebar's edge to resize it; it lights up when you hover it. Double-click it for the standard width; drag it very narrow to collapse the sidebar. When a note is open beside the list, the list's edge has the same bar. Doris remembers both widths and which folders you've opened or closed.

- Folders (and the Inbox) open in the sidebar to show their subfolders, then their open to-dos and notes. Click a note to open it, or a to-do to jump to it in the list; click a to-do's circle to tick it off.
- Drag notes up and down in the sidebar or the list to put them in your own order (new notes go on top). The sidebar and the list share that order. Drop a note on a folder in the sidebar (or the Inbox) to move it there. Hover a note in the sidebar and click its **×** to move it straight to the Bin, without being asked.
- Drag folders in the sidebar too. Drop one on the top or bottom edge of another folder to put it above or below that folder (a line shows where), or in the middle to put it inside (the folder lights up). Drop it on the Inbox to take it back to the top level. Folders keep the order you drag them into; new ones go at the bottom.
- Right-click almost anywhere in the sidebar or the list for **New To-Do**, **New Note** and **New Folder**, plus **New Subfolder** when you click on a folder or something in one. On a folder, the Inbox or a label, the new item goes there. On a to-do or note, it goes in the same folder with the same labels, and a new to-do lands right below the one you clicked. On a section heading, it goes in that section. On empty space, it goes into whatever the list is showing. Folders' menus also have rename, move and delete.
- Add to-dos right in the list: click **+ Add to-do** at the end of a section, or press **Return** on a to-do to start a new one below it. Return on an empty to-do stops; a to-do left empty disappears.
- Drag to-dos to reorder them (grab the ≡ handle that appears on hover), or right-click → **Move Up** / **Move Down**.
- In the box at the top, press **Return** to add a to-do, or **⌘Return** to make a note with that title. The pencil button (or ⇧⌘N) starts an empty note.
- Click a note to open it. In a wide window it opens beside the list; in a narrow one it replaces the list, with a Back button (⌘[).
- The filter button at the top right can show **only to-dos** or **only notes**, and changes how the list is grouped.
- The expand button on an open note (or ⇧⌘F) switches to **focus mode**: just the note, in a centered column. Press Esc or the button again to leave.
- Right-click a to-do to **Turn into Note**, or a note to **Turn into To-Do**. A note's first line becomes the to-do; any other text stays behind as a note, so nothing is lost.

- **Folders** can contain subfolders. Click **+** next to Folders to add one. Right-click a folder to add a subfolder, rename it, move it or delete it. Deleting a folder deletes everything in it: its subfolders go too, and every to-do and note inside moves to the Bin. Doris asks first and says how much is inside. Items restored from the Bin go back to the Inbox, since their folder is gone.
- **Labels** have colors, and an item can have several. Click **+** next to Labels to add one.
- Click a folder (or the Inbox) in the sidebar to open its most recently edited note, counting notes in its subfolders, with the folder's items listed beside it. A folder shown as a board, or with only to-dos showing, just shows its items. Click a label to show only those items.
- New to-dos and notes go into the selected folder, or get the selected label.
- Lists are split into sections by folder. Use the split button to group by label instead, or not at all.
- To change an item's folder or labels, right-click it. You can also use the ••• button on a to-do, or the bar above the note editor.

## Deleting and the Bin

Deleting a to-do or note always asks first, then moves it to the **Bin** (bottom of the sidebar, or ⇧⌘B). In the Bin you can **restore** an item, which puts it back in its folder or the Inbox if that folder is gone, or **delete it forever**. Deleting forever and **Empty Bin** ask again, because they can't be undone. Nothing is removed from the Bin automatically.

## Formatting text in notes

Select some text (or put the cursor in a word) and use the **Format** menu or its shortcuts. Doing it again removes the formatting.

| Keys | Format | Saved as |
|---|---|---|
| ⌘B | Bold | `**text**` |
| ⌘I | Italic | `_text_` |
| ⇧⌘H | Highlight | `==text==` |
| ⇧⌘X | Strikethrough | `~~text~~` |
| ⌘E | Code | `` `text` `` |
| ⌘K | Link | `[text](https://…)` |

The markers stay in the note (faintly), so notes remain plain Markdown.

## Spelling

Misspelt words get a red underline as you type, in notes, note titles, to-dos, board cards and the Quick Note. Right-click an underlined word for suggestions, **Learn Spelling** or **Ignore Spelling**. Words you teach Doris go into the Mac's shared dictionary, so other apps know them too.

**Edit → Spelling and Grammar** has the rest: the spelling panel (⌘:), **Check Document Now** (⌘;), and switches for checking while typing (on), grammar (off) and correcting automatically (follows the Mac's Keyboard setting until you change it). Doris remembers them. The language follows the Mac's settings; the spelling panel lets you pick another.

## Links in notes

Select some text and press **⌘K** (Format → Link…), or type `/link`, and enter a web address. Doris writes it the Markdown way, `[text](https://…)`, and shows the text underlined in the theme's colour; click it to open the page (hover to see the address). The brackets and address stay small and faint after the text, so you can click into them to edit. "example.com" gets `https://` added, and an email address becomes a `mailto:` link.

- Paste a web address while text is selected to turn that text into a link.
- Press ⌘K with the cursor in a link to change its address or **Remove Link** (the text stays).
- Web addresses typed straight into a note are clickable too. Links inside code are left alone.

## Tables in notes

Type `/table` (or Format → Table…) to add a table. It opens in a table editor first:

- Type in the cells; Return moves down a row (and adds one at the bottom). **+ Row** and **+ Column** add more.
- To remove a row or column, click the ⊖ at the end of the row or beside the column letter, or put the cursor in a cell and click **− Row** or **− Column**. Click a column letter or row number to insert one next to it.
- Formula cells show their result; click one to see and edit the formula.
- **Totals** adds a row that adds up each column of numbers.
- **Insert** puts the table in the note, on a line of its own. Click a table in the note to edit it again; right-click it for **Copy Table**, **Copy as Markdown** or **Delete Table**.
- **Copying a table** (right-click → Copy Table, the **Copy Table** button in the table editor, or selecting it with the keyboard and pressing ⌘C) puts it on the clipboard three ways: as a table with the calculated values for spreadsheets, documents and email (Numbers, Excel, Google Sheets, Pages, Mail), as tab-separated values, and as a Markdown table with the formulas. Pasting into another note gives you the table back, formulas and all. Copying text that includes a table copies it as Markdown.

**Calculations.** Start a cell with `=` to calculate, as in a spreadsheet. Columns are A, B, C…; rows count from 1 below the heading row.

| Formula | Means |
|---|---|
| `=B1*C1` | Arithmetic with `+ - * / ^` and brackets; `10%` works too |
| `=SUM(B1:B4)` | A range of cells |
| `=SUM(B)` | Every row above this one in column B (handy for a totals row) |
| `=AVERAGE(…)` `=MIN(…)` `=MAX(…)` `=COUNT(…)` | Other functions (also `PRODUCT`) |
| `=ROUND(B1/3, 2)` `=ABS(B1)` | Rounding and absolute value |

Numbers can be typed with a currency sign and thousands commas (`£1,200.50`); results show the same sign. In the note, results are drawn in the theme's colour and number columns line up on the right. Problems show as `#VALUE` (text where a number was expected), `#DIV/0`, `#REF` (no such cell), `#NAME` (unknown function), `#LOOP` (a formula that depends on itself) or `#ERR` (couldn't read the formula).

Tables are saved as ordinary Markdown pipe tables, formulas included, so other apps can read them. Pasting a Markdown table into a note turns it into a table too.

## Pictures in notes

Drag an image into a note: a screenshot from the Desktop, a file from Finder, or the thumbnail that appears right after you take a screenshot. You can also paste an image with ⌘V (for example a screenshot taken with ⌃⇧⌘4). The picture goes on a line of its own where you drop it, scaled to fit the note. Double-click a picture to open it in Preview; delete it like any character.

To resize a picture, hover it and drag the grip in its bottom-right corner. Or right-click it for **Small**, **Medium**, **Large**, **Fit Width** (as wide as the note) or **Original Size**, plus **Open in Preview** and **Show in Finder**. The width is saved in the note's text the way other Markdown note apps write it: `![image|400](images/…)`.

Doris copies each picture into `~/Library/Application Support/Doris/Images/`, and the note keeps a Markdown line pointing to it (`![image](images/…)`). Pictures are never deleted automatically, so restoring a backup or a note from the Bin always finds them.

## Slash commands in notes

Type `/` in a note to open the command menu. Keep typing to filter it, use ↑ ↓ to choose, Return to run, Esc to close.

| Command | What it does |
|---|---|
| `/todo` | Makes the current line a to-do, in the note's folder and with its labels |
| `/checklist` (or `/checkbox`) | ☐ Checkbox list. Click a box to tick it: the item is struck through. Return adds the next box, Return on an empty one ends the list |
| `/h1` `/h2` `/h3` | Headings |
| `/bullet` `/numbered` | Lists (Return continues the list, Return on an empty item ends it) |
| `/quote` | Quote |
| `/text` | Back to plain text |
| `/divider` | A line across the note |
| `/code` | Code block |
| `/date` `/time` `/datetime` | Insert today's date or the time |
| `/` + a label name | Add or remove that label on the note |
| `/` + a folder name | Move the note to that folder |

A command also works mid-line after a space, e.g. `Call the bank /todo`. Notes are saved as plain text with Markdown-style markers (`# `, `- `, `> `), so nothing is locked in.

## Shortcuts

| Keys | Action |
|---|---|
| ⌃⌥T | Show or hide the window (works in any app) |
| ⌃⌥N | Quick Note (works in any app; ⌥⌘N inside Doris) |
| ⌘N | New to-do |
| ⇧⌘N | New note |
| ⌘↩ | In the add box: add as a note instead of a to-do |
| ⌘[ | Close the open note |
| ⇧⌘F | Focus mode for the open note (Esc to leave) |
| ⇧⌘B | Open the Bin |
| ⌃⌘S | Collapse / expand the sidebar |
| ⌘1 / ⌘2 / ⌘3 | Show to-dos and notes / only to-dos / only notes |
| ⇧⌘T | Turn Always on Top on or off |
| ⇧⌘M | Shrink to the corner icon |
| ⌃⌥⌘4 / 3 / 2 / 6 | Dock to the right at a quarter / a third / half / two thirds of the screen |
| ⇧⌘J | Open or close the AI chat beside a note |
| ⌘, | Settings |
| ⌥⌘T | Themes |
| ⌥⌘1 / ⌥⌘2 | Show as list / as board |
| ⌘W | Hide the window |

## Data

Everything saves automatically to `~/Library/Application Support/Doris/data.json`.

### Backups

Once a day, before the first change, Doris copies `data.json` into the `Backups` folder beside it as `data-YYYY-MM-DD.json`, so each backup is how things stood at the start of that day. The last 14 days are kept.

To go back to one, choose **Restore from Backup…** (File menu or the menu bar icon) and pick a file. Your current data is saved first as `data-before-restore-….json`, so a restore can be undone the same way. **Open Backups Folder** shows the files in Finder.
Data from before the app was renamed stays in `~/Library/Application Support/TodoYeah/` as a backup.
