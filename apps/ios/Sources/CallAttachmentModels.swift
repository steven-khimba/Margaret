import Foundation

struct CallPickedFile: Identifiable {
  let id = UUID().uuidString.lowercased()
  let file: LoadedNoteFile
  var sourcePhotoID: String?
  var upload: NoteFileUpload {
    NoteFileUpload(id: id, name: file.name, contentType: file.contentType,
      byteCount: file.data.count, dataBase64: file.data)
  }
}
struct CallAttachmentSave: Encodable {
  let operation = UUID().uuidString.lowercased()
  let confirmed = true
  let context: LearningSelection
  let text: String
  let excludeLearning: Bool
  let files: [NoteFileUpload]
}
struct CallAttachmentReading: Codable {
  let status: String
  let summary: String
  var valid: Bool { ["ready", "unavailable", "pending"].contains(status) && summary.count <= 6000 }
}
struct CallAttachmentAnalysisRequest: Encodable {
  let operation: String
  let context: LearningSelection
  let noteId: String
}
struct DocumentAttachmentInput: Codable, Equatable {
  let noteId: String
  let fileId: String
}
struct CommercialAttachment: Decodable, Identifiable {
  let noteId: String
  let fileId: String
  let name: String
  let contentType: String
  let byteCount: Int
  let hash: String
  var id: String { fileId }
  var input: DocumentAttachmentInput { .init(noteId: noteId, fileId: fileId) }
  var noteFile: NoteFile {
    NoteFile(id: fileId, name: name, contentType: contentType, byteCount: byteCount, hash: hash)
  }
}
struct VoiceDocumentAttachmentBundle {
  let job: Job
  let files: [DocumentAttachmentInput]
  let photos: [DocumentPhotoInput]
  var filenames: [String: String] = [:]
  var context: LearningSelection { .job(job) }
}
struct CallAttachmentDiscussion: Encodable {
  let type = "saved_call_attachment"
  let context: LearningSelection
  let noteId: String
  let filenames: [String]
  let destination: String
  let estimateId: String?
  let reading: CallAttachmentReading
  var noteText = ""
  var noteTextPartCount = 0
}
