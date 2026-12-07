# Design

SimpleNotes' objects are designed by their responsibilities (Wirfs-Brock
and Wilkerson's Responsibility-Driven Design; Wirfs-Brock and McKean,
*Object Design: Roles, Responsibilities, and Collaborations*). Each
responsibility, something an object knows, does or decides, has one owner:
the object that holds the information it needs. Others ask that object;
they do not work it out again.

[How SimpleNotes is built](architecture.md) says where the parts are; this
says what each object is for.

## Roles

| Role | Here |
|---|---|
| **Information holder** knows facts and answers questions about them | the model's objects (`SNNote`, `SNFolder`, `SNAttachment`), `SNSmartFilter`, `SNClip` |
| **Structurer** keeps objects and the links between them | `SNNotes` (the store, the notes' queries and changes) |
| **Service provider** does one kind of work on request | `SNResolver`, `SNMigration`, `SNMarkdown`, `SNSignIn`, `SNThumbnails`, `SNVersions` (server) |
| **Coordinator** runs a process by asking others, deciding little | `SNSync` (a store's syncs), `SNNoteEditor` (an editing session against syncs), `SNTransfer` (import, export), `SNPeers` (devices nearby), `SNNotebooks` (server) |
| **Controller** decides how a screen answers the user | `SNWindowController` (AppKit), the view controllers in `iOS/` |
| **Interfacer** turns objects into what a person or a system sees, and back | `SNTextBinding`, `SNListLayoutManager`, `SNTableGrid`, `SNClipboard`, `SNTextSystem` (each system's fonts, images, attachments) |

## Where a responsibility goes

- **What an object knows or can work out from what it holds** is a method of
  its class: a note's text as a TopoText (`-[SNNote text]`), its snippet; a
  smart folder's rules, and whether a note meets them.
- **Making a new object** is its class's, in a given context:
  `+[SNNote sn_newInContext:created:]`, `+[SNFolder sn_newNamed:inContext:]`,
  `+[SNAttachment sn_newImageInNote:…]` (and a table's, a file's), each
  given its id and its date by `+[NSManagedObject sn_newOfEntity:inContext:]`;
  `+[TTTable sn_tableWithRows:]` for a table made from rows of text (an
  import's, a paste's). `SNNotes` uses them for what it adds
  (`-addNoteInFolder:`, `-addTableToNote:table:`), and so does an import, in
  a context of its own. A screen never inserts an entity and sets its fields.
- **Finding objects** is `SNNotes`': `-notesInFolder:matching:`,
  `-noteWithID:`, `-attachmentWithID:`.
- **A process across objects** (a sync around an open note, an import) is a
  coordinator's. It asks the objects and the services, and holds no facts
  of its own.
- **A controller** asks `SNNotes` and the binding, and shows what they
  answer. It doesn't build a note's text or its attachments itself.
  Inserting and pasting at the selection, as the text view's own change, is
  the binding's (`-insertImageDataAtSelection:`, `-pasteClipAtSelection:`);
  the controller only decides whether it may (the note editable, not in a
  table).
- **What each system does its own way** (AppKit and UIKit; macOS and GNUstep
  inside AppKit) is behind a shared header, one implementation file for each
  system: `SNTextSystem.h`, `SNTableGrid+System.h`, `SNClipboard.h`. Shared
  code has no `#if`.
- **A free C function** is only for a value's arithmetic or what belongs
  to no object: `SNViewAttributes` (one dictionary of attributes made from
  another), `SNMarkdownOfText`, `SNTypeOfFileNamed`.

## Cards

### Notes (`SNNotes`)
- **Knows:** the store, its sync engine, the open editors, the status shown.
- **Does:** fetches, adds, moves and deletes notes, folders and attachments;
  saves (after a sync when one runs); before a sync writes the editors and
  saves, after one reads the store again and merges what came into the open
  editors; recovers the drafts an editor wrote while a sync ran; shows what
  others saved on the store. Its sync methods pass to `SNSync`.
- **Collaborates with:** `SNSync` (as its party, `SNSyncParty`),
  `ODataSyncEngine`, `SNResolver`, `SNNoteEditor`, `SNMigration`.

### Sync (`SNSync`)
- **Knows:** the server (its service root, transport, credentials), how
  often to sync, whether one runs and with whom, when the last ended.
- **Does:** syncs with the server (now and then, a little after a change,
  when asked, once more after one that ran when asked) or with one remote
  (a peer); sends every note again on request; says how far a sync is and
  how it went.
- **Collaborates with:** `ODataSyncEngine` (as its delegate), its party
  (`SNNotes`), asked to get ready, to take what came and to say the status.

### Note editor (`SNNoteEditor`)
- **Knows:** one open note's text, as a TopoText session of its own replica;
  what of the stored state it has merged.
- **Does:** writes what was typed (to a draft beside the store while a sync
  runs); merges what a sync brought and tells its delegate the edits; adds
  the note's attachments (an image, a file, a table, a pasted table).
- **Collaborates with:** `SNNotes`, its delegate (the screen showing it).

### Note, folder, attachment (`SNNote`, `SNFolder`, `SNAttachment`)
- **Know:** what the model has: a note's text (`bodyText`, a TopoText's
  state), title and dates; a folder's notes and its place; an attachment's
  kind (image, table, file), type, data and size.
- **Decide:** a note's snippet; a file's type by its name
  (`SNTypeOfFileNamed`).
- **Do:** make a new one, in a given context (`+sn_new…`): its id, its
  date, what it starts with.

### Text binding (`SNTextBinding`)
- **Knows:** a text view's storage and the editor's TopoText, kept the same.
- **Does:** turns typing into the text and merged edits into the storage;
  formats paragraphs and characters; inserts images, files and tables (in a
  range, or at the view's selection as the view's own change);
  makes a clip of a range (`-clipOfRange:`) and pastes one
  (`-pasteClip:inRange:`), making its attachments the note's.
- **Decides:** Apple Notes' typing rules in lists; that what the view never
  showed is not deleted on its word.
- **Collaborates with:** the editor (`SNTextSource`), `SNTextSystem`.

### Clip (`SNClip`)
- **Knows:** a piece of rich text and the contents of its attachments,
  apart from any note; whether it keeps its own formatting.
- **Does:** says itself as SimpleNotes' archive, HTML, RTF's attributed
  string, plain text, a table's tab-separated values, an image's data.
- **Decides:** what another application's pasteboard contents are to
  SimpleNotes: a table (HTML that is one table, tab-separated values, a
  Markdown table), an image (one with no text beside it), or nothing.
- **Collaborates with:** `SNClipPart` (an attachment's contents), `TTTable`.

### Clipboard (`SNClipboard`)
- **Does:** writes a clip to the system's general pasteboard in every type
  other applications read, and reads what is there into a clip. AppKit's
  for macOS and GNUstep, UIKit's for iOS.
- **Collaborates with:** `SNClip`; the text views (`SNTextView`,
  `SNUndoTextView`), which ask their delegate (`SNClipping`) for the
  selection's clip and hand it the one pasted.

### Table grid (`SNTableGrid`)
- **Knows:** a table's text views, one a cell, laid over its place in the
  note.
- **Does:** moves between cells (Tab), adds and deletes rows and columns,
  saves the table and merges a sync's edits into the cells shown.
- **Collaborates with:** `SNNotes` (`-tableOfAttachment:`,
  `-saveTable:toAttachment:`), a binding per cell.

### Resolver (`SNResolver`)
- **Decides:** a note changed on two sides: the body merged, the title its
  first line, a table merged, the rest from the side that changed it.

### Transfer (`SNTransfer`)
- **Does:** exports every note as Markdown (a folder, or a zip); imports
  Markdown and HTML (a folder of files, Trilium's export) as notes,
  their images, files and tables attachments.
- **Collaborates with:** `SNMarkdown`, the model's classes (which make
  its notes and attachments), its own context on the store.

## Not yet so

Nothing known. What is found not to follow this is listed here, to be
moved where it belongs when the code around it changes.
