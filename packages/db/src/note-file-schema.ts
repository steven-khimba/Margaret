// Bounded chunks keep files below SQLite's per-row size limit in private workspaces.
export function noteFileSchema(businessId: string) {
  const tenant = `text NOT NULL REFERENCES businesses(id) CHECK(business_id='${businessId.replaceAll("'", "''")}')`;
  return `
CREATE UNIQUE INDEX IF NOT EXISTS notes_business_identity ON notes(business_id,id);
CREATE TABLE IF NOT EXISTS note_files(id text PRIMARY KEY,business_id ${tenant},note_id text NOT NULL,position integer NOT NULL CHECK(position BETWEEN 0 AND 4),name text NOT NULL,content_type text NOT NULL,byte_count integer NOT NULL CHECK(byte_count BETWEEN 1 AND 5242880),content_hash text NOT NULL,UNIQUE(business_id,id),FOREIGN KEY(business_id,note_id) REFERENCES notes(business_id,id));
CREATE TABLE IF NOT EXISTS note_file_chunks(business_id ${tenant},file_id text NOT NULL,position integer NOT NULL CHECK(position>=0),data_base64 text NOT NULL,PRIMARY KEY(business_id,file_id,position),FOREIGN KEY(business_id,file_id) REFERENCES note_files(business_id,id));
`;
}
