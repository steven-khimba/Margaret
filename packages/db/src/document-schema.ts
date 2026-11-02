// Current private workspace document schema. Approved artifacts and template history never change in place.
export function documentSchema(businessId: string): string {
  const owner = "'" + businessId.replaceAll("'", "''") + "'";
  const tenant = `text NOT NULL REFERENCES businesses(id) CHECK(business_id=${owner})`;
  const created =
    "text NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))";
  const json = "text NOT NULL CHECK(json_valid(payload))";
  const tables = `
CREATE TABLE document_profiles(business_id ${tenant} PRIMARY KEY,version integer NOT NULL,payload ${json});
CREATE TABLE document_template_versions(id text PRIMARY KEY,business_id ${tenant},version integer NOT NULL,parent_id text,base_id text NOT NULL,customized integer NOT NULL CHECK(customized IN (0,1)),payload ${json},content_hash text NOT NULL,operation_id text NOT NULL,input_hash text NOT NULL,created_by text NOT NULL,created_at ${created},UNIQUE(business_id,id),UNIQUE(business_id,version),UNIQUE(business_id,operation_id),FOREIGN KEY(business_id,parent_id) REFERENCES document_template_versions(business_id,id));
CREATE TABLE document_template_preferences(business_id ${tenant} PRIMARY KEY,version integer NOT NULL,template_id text,confirmed integer NOT NULL CHECK(confirmed IN (0,1)),FOREIGN KEY(business_id,template_id) REFERENCES document_template_versions(business_id,id));
CREATE TABLE document_assets(id text PRIMARY KEY,business_id ${tenant},job_id text,customer_id text,context_version integer,purpose text NOT NULL CHECK(purpose IN ('photo','logo')),width integer NOT NULL,height integer NOT NULL,content_hash text NOT NULL,data_base64 text NOT NULL,operation_id text NOT NULL,input_hash text NOT NULL,created_by text NOT NULL,created_at ${created},UNIQUE(business_id,id),UNIQUE(business_id,operation_id),CHECK((purpose='logo' AND job_id IS NULL AND customer_id IS NULL AND context_version IS NULL) OR (purpose='photo' AND job_id IS NOT NULL AND customer_id IS NOT NULL AND context_version IS NOT NULL)),FOREIGN KEY(business_id,job_id) REFERENCES jobs(business_id,id),FOREIGN KEY(business_id,customer_id) REFERENCES customers(business_id,id));
CREATE TABLE commercial_documents(id text PRIMARY KEY,business_id ${tenant},job_id text NOT NULL,customer_id text NOT NULL,context_version integer NOT NULL,kind text NOT NULL CHECK(kind IN ('estimate','quote','invoice','credit_note')),version integer NOT NULL,status text NOT NULL DEFAULT 'draft' CHECK(status IN ('draft','approved')),payload ${json},content_hash text NOT NULL,net integer NOT NULL,tax integer NOT NULL,total integer NOT NULL,currency text NOT NULL,customer_name text NOT NULL,job_title text NOT NULL,number text,approved_at text,approved_by text,source_invoice_id text,created_by text NOT NULL,created_at ${created},UNIQUE(business_id,id),UNIQUE(business_id,number),FOREIGN KEY(business_id,job_id) REFERENCES jobs(business_id,id),FOREIGN KEY(business_id,customer_id) REFERENCES customers(business_id,id),FOREIGN KEY(business_id,source_invoice_id) REFERENCES commercial_documents(business_id,id));
CREATE UNIQUE INDEX single_full_credit ON commercial_documents(business_id,source_invoice_id) WHERE kind='credit_note' AND status='approved';
CREATE TABLE commercial_document_versions(business_id ${tenant},document_id text NOT NULL,version integer NOT NULL,payload ${json},content_hash text NOT NULL,operation_id text NOT NULL,input_hash text NOT NULL,created_by text NOT NULL,created_at ${created},PRIMARY KEY(business_id,document_id,version),UNIQUE(business_id,operation_id),FOREIGN KEY(business_id,document_id) REFERENCES commercial_documents(business_id,id));
CREATE TABLE commercial_document_files(business_id ${tenant},document_id text NOT NULL,version integer NOT NULL,content_hash text NOT NULL,pdf_hash text NOT NULL,payload ${json},data_base64 text NOT NULL,created_at ${created},PRIMARY KEY(business_id,document_id),FOREIGN KEY(business_id,document_id,version) REFERENCES commercial_document_versions(business_id,document_id,version));
CREATE TABLE commercial_document_counters(business_id ${tenant},kind text NOT NULL,next_number integer NOT NULL,PRIMARY KEY(business_id,kind));
CREATE TABLE document_photo_references(business_id ${tenant},document_id text NOT NULL,version integer NOT NULL,asset_id text NOT NULL,PRIMARY KEY(business_id,document_id,version,asset_id),FOREIGN KEY(business_id,document_id,version) REFERENCES commercial_document_versions(business_id,document_id,version),FOREIGN KEY(business_id,asset_id) REFERENCES document_assets(business_id,id));
CREATE TABLE document_logo_references(business_id ${tenant},template_id text NOT NULL,asset_id text NOT NULL,PRIMARY KEY(business_id,template_id,asset_id),FOREIGN KEY(business_id,template_id) REFERENCES document_template_versions(business_id,id),FOREIGN KEY(business_id,asset_id) REFERENCES document_assets(business_id,id));
CREATE INDEX commercial_documents_list ON commercial_documents(business_id,created_at DESC,id);
`;
  const immutable = [
    "document_template_versions",
    "commercial_document_versions",
    "commercial_document_files",
  ]
    .map(
      (
        table,
      ) => `CREATE TRIGGER ${table}_immutable_update BEFORE UPDATE ON ${table} BEGIN SELECT RAISE(ABORT,'Immutable document record'); END;
CREATE TRIGGER ${table}_immutable_delete BEFORE DELETE ON ${table} BEGIN SELECT RAISE(ABORT,'Immutable document record'); END;`,
    )
    .join("\n");
  return (
    tables +
    immutable +
    `
CREATE TRIGGER document_assets_immutable BEFORE UPDATE ON document_assets BEGIN SELECT RAISE(ABORT,'Immutable photo'); END;
CREATE TRIGGER commercial_documents_immutable_update BEFORE UPDATE ON commercial_documents WHEN OLD.status='approved' BEGIN SELECT RAISE(ABORT,'Approved document is immutable'); END;
CREATE TRIGGER commercial_documents_immutable_delete BEFORE DELETE ON commercial_documents WHEN OLD.status='approved' BEGIN SELECT RAISE(ABORT,'Approved document is immutable'); END;
CREATE TRIGGER commercial_documents_approval BEFORE UPDATE OF status ON commercial_documents WHEN NEW.status='approved' BEGIN
 SELECT CASE WHEN NOT EXISTS(SELECT 1 FROM commercial_document_files f WHERE f.business_id=NEW.business_id AND f.document_id=NEW.id AND f.version=NEW.version AND f.content_hash=NEW.content_hash) THEN RAISE(ABORT,'Approval requires matching PDF') END;
END;
CREATE TRIGGER commercial_documents_initial BEFORE INSERT ON commercial_documents WHEN NEW.status<>'draft' BEGIN SELECT RAISE(ABORT,'Document must start as draft'); END;`
  );
}
