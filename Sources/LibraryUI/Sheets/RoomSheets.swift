import DesignCore
import NookTheme
import SwiftUI

struct SaveRoomSheet: View {
  let room: Room, session: ProjectSession, workspace: Workspace, library: LibraryStore, close: () -> Void
  @State private var name = ""
  @State private var error: String?
  var body: some View {
    let styled = RoomTransfer.capture(room.id, name: name, design: session.project.design, plan: session.project.plan)
    SheetFrame(title: "Save this styled room", width: 440, height: 420, close: close) {
      VStack(alignment: .leading, spacing: 12) {
        if let styled { StyledRoomPreview(room: styled).frame(maxWidth: .infinity).frame(height: 170).background(Theme.canvas, in: .rect(cornerRadius: 10)) }
        TextField("Name", text: $name).textFieldStyle(.roundedBorder).font(.ui(13)).onSubmit(save)
        Hint("Saves \(Words.count(styled?.items.count ?? 0, "item")) with the wall and floor finishes. Use it in another room or project from My Library.")
        if let error { Text(error).font(.ui(12)).foregroundStyle(Theme.bad) }
      }.padding(20)
    } buttons: {
      Spacer(); Button("Cancel", action: close).buttonStyle(SoftButton())
      Button("Save room", action: save).buttonStyle(PrimaryButton()).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
    }
    .onAppear { name = "\(session.project.name) \(room.name.lowercased())" }
  }
  private func save() {
    let n = name.trimmingCharacters(in: .whitespaces)
    guard !n.isEmpty, let s = RoomTransfer.capture(room.id, name: n, design: session.project.design, plan: session.project.plan) else { return }
    do { try session.vault.copy(s.files, to: library.vault); library.edit { $0.rooms.append(s) }; workspace.toast = "\(n) saved to My Library"; close() } catch { self.error = "Could not save the pictures used in this room." }
  }
}
extension StyledRoom {
  var files: Set<String> { items.reduce(into: Set([wall?.image, floor?.image].compactMap { $0 })) { $0.formUnion($1.asset.files) } }
}

struct ApplyRoomSheet: View {
  let styled: StyledRoom, session: ProjectSession, workspace: Workspace, library: LibraryStore, close: () -> Void
  @State private var room: UUID?
  @State private var replace = true
  @State private var working = false
  @State private var missing: [RoomTransfer.Unplaced]?
  @State private var error: String?
  private var rooms: [Room] { session.project.plan.rooms }
  var body: some View {
    SheetFrame(title: missing == nil ? "Use “\(styled.name)”" : "Room furnished", width: 480, height: 470, close: close) {
      if let missing { results(missing) } else { choose }
    } buttons: {
      Spacer()
      if missing != nil { Button("Done", action: close).buttonStyle(PrimaryButton()) }
      else {
        Button("Cancel", action: close).buttonStyle(SoftButton())
        if working { ProgressView().controlSize(.small) }
        Button("Furnish room", action: apply).buttonStyle(PrimaryButton()).disabled(room == nil || working)
      }
    }
    .onAppear { room = workspace.room ?? rooms.first { $0.kind == styled.kind }?.id ?? rooms.first?.id }
  }
  private var choose: some View {
    VStack(alignment: .leading, spacing: 14) {
      StyledRoomPreview(room: styled).frame(maxWidth: .infinity).frame(height: 170).background(Theme.canvas, in: .rect(cornerRadius: 10))
      if rooms.isEmpty { Hint("This project has no rooms yet. Draw one in Floor plan first.") }
      else {
        Picker("Room", selection: $room) { ForEach(rooms) { Text($0.name).tag(Optional($0.id)) } }.font(.ui(13))
        Picker("What is there now", selection: $replace) { Text("Replace it").tag(true); Text("Keep it and add").tag(false) }.pickerStyle(.radioGroup).font(.ui(13))
        Hint("Nook moves things to suit the new room and tells you what did not fit. Locked items always stay. One undo brings everything back.")
      }
      if let error { Text(error).font(.ui(12)).foregroundStyle(Theme.bad) }
    }.padding(20)
  }
  private func results(_ missing: [RoomTransfer.Unplaced]) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("\(styled.items.count - missing.count) of \(styled.items.count) items placed.").font(.ui(13, .semibold)).foregroundStyle(Theme.ink)
      Hint("These did not fit. You can add smaller versions from the catalog.")
      ScrollView { VStack(alignment: .leading, spacing: 6) { ForEach(missing) { m in HStack { Text(m.name).foregroundStyle(Theme.ink); Spacer(); Text(m.reason).foregroundStyle(Theme.muted) }.font(.ui(12.5)).padding(9).background(Theme.card, in: .rect(cornerRadius: 8)) } } }
    }.padding(20)
  }
  private func apply() {
    guard let room else { return }
    do { try library.vault.copy(styled.files, to: session.vault) } catch { self.error = "Some pictures used in this room are missing from the library."; return }
    working = true
    let start = session.project.design, plan = session.project.plan, styled = styled, replace = replace
    Task {
      let (design, left) = await Task.detached(priority: .userInitiated) { () -> (Design, [RoomTransfer.Unplaced]) in
        var d = start
        let left = RoomTransfer.apply(styled, to: room, plan: plan, replacing: replace, design: &d)
        return (d, left)
      }.value
      working = false
      guard session.project.design == start, session.project.plan == plan else { error = "The room changed meanwhile. Try again."; return }
      session.editDesign("Use styled room") { $0 = design }
      workspace.selection = []; workspace.room = room
      if left.isEmpty { workspace.toast = "\(styled.name) is in place"; close() } else { missing = left }
    }
  }
}
