extension PersonalDictionary {
    /// The entries after a person changed `heard`, which Cadence wrote, into
    /// `written`. Nil means there is nothing to change.
    ///
    /// Entries the person typed in are never altered. A learned entry follows the
    /// latest correction, so a wrong lesson is undone by correcting it back.
    public func learning(heard: String, written: String) -> [DictionaryEntry]? {
        guard let heardForm = Phrase(heard), let writtenForm = Phrase(written) else { return nil }
        var changed = entries
        var forms = [heard]

        if let index = entries.firstIndex(where: { $0.covers(heardForm) }) {
            let old = entries[index]
            guard old.isLearned, old.written != written else { return nil }
            let others = old.heardAs.filter { Phrase($0) != writtenForm }
            if others.count < old.heardAs.count {
                // Back to the word that was heard, so that lesson was wrong.
                let kept = try? DictionaryEntry(
                    written: old.written, heardAs: others, isLearned: true)
                changed.replaceSubrange(
                    index...index, with: others.isEmpty ? [] : [kept].compactMap(\.self))
                return changed
            }
            changed.remove(at: index)
            forms = old.heardAs + forms
        }

        if let index = changed.firstIndex(where: { Phrase($0.written) == writtenForm }) {
            guard changed[index].isLearned else { return nil }
            forms = changed.remove(at: index).heardAs + forms
        }
        var seen: Set<Phrase> = [writtenForm]
        forms = forms.filter { form in Phrase(form).map { seen.insert($0).inserted } ?? false }
        guard let entry = try? DictionaryEntry(written: written, heardAs: forms, isLearned: true)
        else { return nil }
        changed.append(entry)
        // A clash with an entry the person typed in: theirs wins.
        guard (try? PersonalDictionary(changed)) != nil else { return nil }
        return changed
    }
}

extension DictionaryEntry {
    fileprivate func covers(_ form: Phrase) -> Bool {
        ([written] + heardAs).contains { Phrase($0) == form }
    }
}
