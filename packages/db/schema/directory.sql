CREATE TABLE businesses (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  country TEXT NOT NULL CHECK(country IN ('IE','GB')),
  currency TEXT NOT NULL CHECK(currency IN ('EUR','GBP')),
  owner_user_id TEXT NOT NULL UNIQUE
);
CREATE TABLE memberships (
  business_id TEXT NOT NULL REFERENCES businesses(id),
  user_id TEXT NOT NULL,
  role TEXT NOT NULL CHECK(role IN ('owner','admin','crew')),
  PRIMARY KEY (business_id,user_id)
);
CREATE INDEX memberships_user ON memberships(user_id,business_id);
