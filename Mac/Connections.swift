import AppKit

// Deliberately exclude passwords from the serialized model.
struct ProfileStore {
  let defaults: UserDefaults
  var entries: [String: [String]] {
    get {
      (defaults.dictionary(forKey: "connections.v1") as? [String: [String]] ?? [:]).filter {
        $0.value.count == 4
      }
    }
    nonmutating set { defaults.set(newValue, forKey: "connections.v1") }
  }
}
extension Workspace {
  func loadProfiles() {
    profiles.removeAllItems()
    profiles.addItem(withTitle: "Saved connections")
    for name in store.entries.keys.sorted() {
      profiles.addItem(withTitle: name)
    }
    profiles.target = self
    profiles.action = #selector(selectProfile)
  }
  @objc func selectProfile() {
    guard let name = profiles.titleOfSelectedItem, let fields = store.entries[name] else { return }
    guard task == nil else {
      profiles.selectItem(at: 0)
      return
    }
    host.stringValue = fields[0]
    port.stringValue = fields[1]
    user.stringValue = fields[2]
    db.stringValue = fields[3]
    connectionChanged()
    window.makeFirstResponder(password)
  }
  func connectionChanged() {
    password.stringValue = ""
    generation += 1
    work.cancelAllOperations()
    lastSQL = ""
    snapshot = nil
    result = ResultSet()
    changes = nil
    showingDiff = false
    pin.isEnabled = false
    compare.isEnabled = false
    compare.title = "Compare"
    pin.title = "Pin result"
    resetScope()
    keyMenu.removeAllItems()
    filter.stringValue = ""
    metrics.stringValue = "—"
    history = []
    for b in historyButtons {
      b.isHidden = true
      b.title = ""
      b.toolTip = nil
    }
    display(result)
    report("Connection changed · Review the SQL before running.")
  }
  @objc func editedConnection(_ notification: Notification) {
    profiles.selectItem(at: 0)
    connectionChanged()
  }
  @objc func saveProfile() {
    guard !activeEndpoint.contains("") else {
      report("Enter host, port, database and user.")
      return
    }
    let alert = NSAlert()
    alert.messageText = "Save connection on this Mac"
    alert.informativeText =
      "Host, port, database and user are stored in preferences. Passwords are never saved."
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
    field.stringValue = String((db.stringValue + " @ " + host.stringValue).prefix(60))
    alert.accessoryView = field
    alert.addButton(withTitle: "Save")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty, name != "Saved connections", store.entries[name] == nil else {
      report("Choose a new, nonempty name.")
      return
    }
    store.entries[name] = activeEndpoint
    loadProfiles()
    profiles.selectItem(withTitle: name)
    report("Saved \(name) without a password.")
  }
  @objc func removeProfile() {
    guard profiles.indexOfSelectedItem > 0, let name = profiles.titleOfSelectedItem else {
      report("Select a saved connection first.")
      return
    }
    let alert = NSAlert()
    alert.messageText = "Remove \(name) from saved connections?"
    alert.addButton(withTitle: "Remove")
    alert.addButton(withTitle: "Cancel")
    if alert.runModal() == .alertFirstButtonReturn {
      store.entries[name] = nil
      loadProfiles()
      report("Removed saved connection. Current fields remain available.")
    }
  }
}
