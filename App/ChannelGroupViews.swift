import FooTubeCore
import SwiftUI

/// The Groups submenu of a channel: the groups, the ones it is in with a checkmark, and New Group.
struct ChannelGroupMenu: View {
    let channelID: String
    let onNewGroup: () -> Void

    @Environment(SubscriptionsModel.self) private var subscriptions

    var body: some View {
        Menu("Groups", systemImage: "folder") {
            ForEach(subscriptions.groups) { group in
                Button {
                    subscriptions.toggleGroup(group.id, for: channelID)
                } label: {
                    if group.channels.contains(channelID) {
                        Label(group.name, systemImage: "checkmark")
                    } else {
                        Text(group.name)
                    }
                }
            }
            Button("New Group…", systemImage: "plus", action: onNewGroup)
        }
    }
}

/// Long-press menu of a group in the filter list.
struct GroupMenu: View {
    let group: ChannelGroup
    @Binding var prompt: GroupPrompt?

    var body: some View {
        Button("Rename Group…", systemImage: "pencil") { prompt = .rename(group) }
        Button("Delete Group…", systemImage: "trash", role: .destructive) { prompt = .delete(group) }
    }
}

/// A question about a group that a menu asked for. The menu is gone by then, so the list shows it
/// (`groupPrompts`).
enum GroupPrompt: Equatable {
    /// The new group starts with this channel.
    case create(channelID: String)
    case rename(ChannelGroup)
    case delete(ChannelGroup)
}

extension View {
    /// Asks for a group's name, or whether to delete it, whenever `prompt` is set.
    func groupPrompts(_ prompt: Binding<GroupPrompt?>) -> some View {
        modifier(GroupPrompts(prompt: prompt))
    }
}

private struct GroupPrompts: ViewModifier {
    @Binding var prompt: GroupPrompt?

    @Environment(SubscriptionsModel.self) private var subscriptions
    /// The question on screen; kept after the alert closed, since its buttons act on it.
    @State private var current: GroupPrompt?
    @State private var name = ""
    @State private var asksName = false
    @State private var asksDelete = false

    func body(content: Content) -> some View {
        content
            .onChange(of: prompt) { _, next in
                guard let next else { return }
                current = next
                prompt = nil
                switch next {
                case .create:
                    name = ""
                    asksName = true
                case let .rename(group):
                    name = group.name
                    asksName = true
                case .delete:
                    asksDelete = true
                }
            }
            .alert("Group Name", isPresented: $asksName) {
                TextField("Name", text: $name)
                Button("Save", action: save)
                Button("Cancel", role: .cancel) {}
            }
            .alert("Delete this group?", isPresented: $asksDelete) {
                Button("Delete", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("You stay subscribed to its channels.")
            }
    }

    private func save() {
        switch current {
        case let .create(channelID): subscriptions.createGroup(name, with: channelID)
        case let .rename(group): subscriptions.renameGroup(group.id, to: name)
        case .delete, nil: break
        }
    }

    private func delete() {
        if case let .delete(group) = current {
            subscriptions.deleteGroup(group.id)
        }
    }
}
