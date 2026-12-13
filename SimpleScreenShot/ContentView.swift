import SwiftUI
import Playgrounds

struct ContentView: View {
    var body: some View {
        MainView()
            .environment(AppState())
    }
}

#Preview {
    ContentView()
}

#Playground {
    _ = 1 + 2
}
