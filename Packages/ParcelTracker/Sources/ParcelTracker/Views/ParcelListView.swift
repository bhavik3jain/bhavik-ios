import SwiftData
import Core
import SwiftUI

struct ParcelListView: View {
    @Environment(\.modelContext) private var modelContext
    @SyncedSecret(ParcelTrackerModule.fedExKeyDefaultsKey) private var fedExKey
    @SyncedSecret(ParcelTrackerModule.fedExSecretDefaultsKey) private var fedExSecret

    @Query(filter: #Predicate<Parcel> { !$0.isArchived }, sort: \Parcel.addedAt, order: .reverse)
    private var parcels: [Parcel]

    @State private var showingAdd = false
    @State private var isRefreshing = false
    @State private var opened: Parcel?
    @Environment(\.moduleLayout) private var layout

    private var active: [Parcel] { OrderFacts.coming(parcels) }
    private var delivered: [Parcel] { parcels.filter { $0.status.isSettled } }

    var body: some View {
        NavigationStack {
            Group {
                if parcels.isEmpty {
                    ModuleEmpty("No orders", systemImage: "shippingbox", message: "Add a tracking number and the carrier is worked out for you.") {
                        Button("Add Order") { showingAdd = true }
                            .modulePrimaryAction()
                    }
                } else if layout == .sidebar {
                    MacOrdersView(parcels: parcels, open: { opened = $0 }, delete: { modelContext.delete($0) })
                } else {
                    phoneList
                    .refreshable { await refreshAll() }
                }
            }
            .navigationTitle("Orders")
            .moduleScreen()
            .navigationDestination(item: $opened) { parcel in
                ParcelDetailView(parcel: parcel, router: router)
            }
            .debugOpensFirstItem { opened = parcels.first }
            .toolbar {
                // Pull-to-refresh has no Mac equivalent; the toolbar does.
                if layout == .sidebar {
                    BarItem {
                        Button {
                            Task { await refreshAll() }
                        } label: {
                            Label("Refresh Tracking", systemImage: "arrow.clockwise")
                        }
                        .disabled(isRefreshing)
                        .help("Check every carrier for updates")
                    }
                }
                BarItem {
                    Button {
                        showingAdd = true
                    } label: {
                        Label("Add Order", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAdd) {
                AddParcelView()
            }
        }
    }

    /// The one that's nearest on the navy card, the rest of what's coming,
    /// then what has come. Rows of a list, all of them, so each swipes away.
    private var phoneList: some View {
        ModuleList {
            if let lead = active.first {
                Section {
                    Button { opened = lead } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            OrderLeadCard(facts: OrderFacts(parcel: lead))
                            if !lead.lastErrorMessage.isEmpty {
                                OrderProblem(message: lead.lastErrorMessage).padding(.horizontal, 4)
                            }
                        }
                    }
                    .buttonStyle(.pressable)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .swipeActions(edge: .trailing) {
                        Button("Delete", systemImage: "trash", role: .destructive) { modelContext.delete(lead) }
                    }
                }
            } else {
                Section {
                    EmptyStateCard("Nothing on its way", button: "Add Order") { showingAdd = true }
                        .listRowInsets(EdgeInsets())
                }
            }
            let others = Array(active.dropFirst())
            if !others.isEmpty {
                Section("Also on the way") {
                    ForEach(others) { row(for: $0) }
                        .onDelete { delete(others, at: $0) }
                }
            }
            if !delivered.isEmpty {
                Section("Delivered") {
                    ForEach(delivered) { row(for: $0) }
                        .onDelete { delete(delivered, at: $0) }
                }
            }
        }
    }

    private func row(for parcel: Parcel) -> some View {
        NavigationLink {
            ParcelDetailView(parcel: parcel, router: router)
        } label: {
            OrderRow(facts: OrderFacts(parcel: parcel))
        }
    }

    private var router: CarrierRouter {
        var clients: [any CarrierClient] = []
        if !fedExKey.isEmpty, !fedExSecret.isEmpty {
            clients.append(FedExClient(apiKey: fedExKey, apiSecret: fedExSecret))
        }
        return CarrierRouter(clients: clients)
    }

    private func refreshAll() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let router = router
        for parcel in parcels where parcel.carrier.supportsAutomaticTracking {
            await ParcelRefresher.refresh(parcel, using: router, context: modelContext)
        }
    }

    private func delete(_ source: [Parcel], at offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(source[index])
        }
    }
}
