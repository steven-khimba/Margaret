# From a spoken job to a draft PDF

The latest completed owner call at 17:16 UTC on 3 November requested a quieter address lookup, no intermediate save screen, a PDF that can be checked and closed by voice, a remembered layout choice, and direct Camera, Photos and Files controls. The caller also had to repeat a hang-up request. The private transcript and customer details are not part of this release.

The plan was to keep the conversation on screen until the app needs input or has a verified PDF, bind spoken review to that specific preview, reuse the versioned business template preference, and launch the device pickers directly. The call still confirms a job before saving. It still opens the editor if prices are missing and asks for a job when no safe selection exists. A draft review does not issue or send a document.

Review fixes:

- Report the PDF as displayed from the view. Give each replacement preview a new key so a late confirmation cannot close the wrong PDF. If a failed PDF download later succeeds, update the live session without resubmitting the original tool result.
- Consume queued attachments when the server confirms those files in the saved draft, independently of when its preview becomes visible.
- Use the displayed template and expected preference version for spoken layout acceptance. An ordinary document check alone makes no template change. A manual save retry retains the original job operation.
- Keep manual recovery available for a save with an unknown outcome, an unfinished attachment batch, an ambiguous job, or an unavailable PDF. Existing clients keep their manual job review and existing session retry identities.
- Give the speech model and the delegated backend separate hang-up instructions. A clear caller request triggers the disconnect tool without waiting for another turn. Quoted speech and silence remain insufficient.
