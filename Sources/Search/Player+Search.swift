import Foundation

@MainActor final class SearchSession {
  let catalogSearch = CatalogSearch()
  var searchTask: Task<Void, Never>?
  var onlineSearchTask: Task<Void, Never>?
  var pendingSubmitTask: Task<Void, Never>?
  var debounce: Task<Void, Never>?
  var searchRevision = 0
}

extension Player {
  func cancelPendingSubmit() {
    searchSession.pendingSubmitTask?.cancel()
    searchSession.pendingSubmitTask = nil
    submittingSearch = false
  }

  func openQueryInSpotify() {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return }
    cancelPendingSubmit()
    spotify.openSearch(q)
    collapse()
  }

  func queryDidChange() {
    searchIssue = ""
    selection = nil
    mergeResults()
  }

  func mergeResults() {
    searchSession.searchRevision += 1
    let ticket = searchSession.searchRevision
    cancelPendingSubmit()
    searchSession.searchTask?.cancel()
    searchSession.onlineSearchTask?.cancel()
    searchSession.debounce?.cancel()
    searchSession.debounce = nil

    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)

    if q.isEmpty {
      searchState = .idle
      let pins = pinnedItems.map(\.asEntry)
      Task {
        let recent = await listeningHistory.recentEntries(limit: 20)
        guard searchSession.searchRevision == ticket,
          query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }
        let selectedID = selection.flatMap { matches.indices.contains($0) ? matches[$0].id : nil }
        var seen = Set(pins.map(\.id))
        let combined = pins + recent.filter { seen.insert($0.id).inserted }
        matches = combined
        selection = selectedID.flatMap { id in matches.firstIndex(where: { $0.id == id }) }
        resize()
      }
      if !pins.isEmpty && matches.isEmpty {
        matches = pins
      }
      resize()
      return
    }

    if let parsed = SpotifyLinkParser.parseURI(from: q) {
      searchState = .link
      matches = [
        Entry(
          id: "pill:playlink:\(parsed.uri)",
          title: "Воспроизвести в Spotify",
          detail: parsed.uri,
          source: .action
        ),
        Entry(
          id: "pill:pin:\(parsed.uri)",
          title: "Закрепить в Pill",
          detail: "Сохранит название и обложку локально",
          source: .action
        ),
      ]
      selection = nil
      resize()
      return
    }

    searchState = .searching
    let pinHits = pinnedItems.filter {
      SearchRanking.matchesTokens(query: q, fields: [$0.title, $0.subtitle])
    }.map(\.asEntry)

    var latestLocal = [Entry]()
    var latestRemote = [Entry]()
    var latestAffinities = [String: Double]()
    var localDone = false
    var onlineDone = q.count < 2

    let rebuild: @MainActor () -> Void = { [weak self] in
      guard let self, self.searchSession.searchRevision == ticket,
        self.query.trimmingCharacters(in: .whitespacesAndNewlines) == q
      else { return }
      let selectedID = self.selection.flatMap {
        self.matches.indices.contains($0) ? self.matches[$0].id : nil
      }
      self.matches = SearchRanking.mergeAndRank(
        query: q,
        pins: pinHits,
        history: latestLocal,
        remote: latestRemote,
        artistAffinities: latestAffinities
      )
      if let selectedID, let idx = self.matches.firstIndex(where: { $0.id == selectedID }) {
        self.selection = idx
      } else {
        self.selection = nil
      }
      if localDone && onlineDone {
        self.searchState = .settled
      }
      self.resize()
    }

    matches = pinHits
    resize()

    searchSession.searchTask = Task {
      let local = await listeningHistory.search(q, limit: 8)
      let affinities = await listeningHistory.artistAffinities()
      guard !Task.isCancelled, searchSession.searchRevision == ticket,
        query.trimmingCharacters(in: .whitespacesAndNewlines) == q
      else { return }
      latestLocal = local
      latestAffinities = affinities
      localDone = true
      rebuild()
    }

    guard q.count >= 2 else { return }
    // Enter cancels only the delay. Both paths use the same request and result merger.
    let delay = Task<Void, Never> { try? await Task.sleep(nanoseconds: 200_000_000) }
    searchSession.debounce = delay
    searchSession.onlineSearchTask = Task {
      let catalog = searchSession.catalogSearch
      let result: [Entry]
      if let cached = await catalog.cached(q) {
        delay.cancel()
        result = cached
      } else {
        await delay.value
        guard !Task.isCancelled, searchSession.searchRevision == ticket else { return }
        result = await catalog.search(q)
      }
      guard !Task.isCancelled, searchSession.searchRevision == ticket else { return }
      latestRemote = result
      onlineDone = true
      rebuild()
    }
  }

  func submitSelection() {
    if let sel = selection, matches.indices.contains(sel) {
      choose(matches[sel])
      return
    }
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if !q.isEmpty, selection == nil, let top = matches.first {
      choose(top)
      return
    }
    if searchState == .settled && !q.isEmpty
      && (matches.isEmpty || selection == matches.count)
    {
      openQueryInSpotify()
      return
    }
    if searchState == .searching && matches.isEmpty && !q.isEmpty {
      guard searchSession.pendingSubmitTask == nil else { return }
      submittingSearch = true
      searchSession.debounce?.cancel()
      let localT = searchSession.searchTask
      let onlineT = searchSession.onlineSearchTask
      searchSession.pendingSubmitTask = Task { @MainActor [weak self] in
        defer {
          if !Task.isCancelled {
            self?.searchSession.pendingSubmitTask = nil
            self?.submittingSearch = false
          }
        }
        await withTaskGroup(of: Void.self) { group in
          group.addTask {
            await localT?.value
            await onlineT?.value
          }
          group.addTask {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
          }
          await group.next()
          group.cancelAll()
        }
        guard let self, !Task.isCancelled, self.expanded,
          self.query.trimmingCharacters(in: .whitespacesAndNewlines) == q
        else { return }
        if self.searchState == .searching {
          self.searchState = .settled
        }
        if let top = self.matches.first {
          self.choose(top)
        }
      }
    }
  }

}
