# Scribe to-do

- [ ] **Custom vocabulary.** Let users add names, product terms, and acronyms to a local dictionary. Use those entries to help the speech recognizer pick up unfamiliar terms and preserve their preferred spelling.
- [ ] **Voice editing commands.** Map spoken phrases to edits in the current transcript. Saying “delete last word” should remove the preceding word and omit the spoken command from the transcript. Repeating the command should delete one more word each time. Decide how users can dictate the command phrase literally.
- [ ] **Stutter cleanup.** Extend the current fragment cleanup to catch more false starts and accidental repetitions. Preserve intentional repetition and the speaker’s meaning.
- [ ] **Capitalization cleanup.** Add a fast, on-device pass after recognition to fix obvious capitalization errors. Respect dictionary spellings and leave code and identifiers intact.
