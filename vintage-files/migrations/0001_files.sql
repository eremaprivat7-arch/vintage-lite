CREATE TABLE sessions(id TEXT PRIMARY KEY, expires INTEGER NOT NULL);
CREATE TABLE attempts(ip TEXT PRIMARY KEY, until_ts INTEGER, n INTEGER);
CREATE TABLE releases(id INTEGER PRIMARY KEY, version TEXT UNIQUE NOT NULL, notes TEXT, files TEXT, created INTEGER, source INTEGER);
CREATE TABLE panel(id INTEGER PRIMARY KEY CHECK(id=1), rev INTEGER DEFAULT 0, live INTEGER REFERENCES releases(id), draft TEXT, publish TEXT);
INSERT INTO panel(id) VALUES(1);
CREATE TRIGGER publish_snapshot AFTER UPDATE OF publish ON panel WHEN NEW.publish IS NOT NULL BEGIN
 INSERT INTO releases(version,notes,files,created,source)
 VALUES(json_extract(NEW.publish,'$.version'),json_extract(NEW.publish,'$.notes'),json_extract(NEW.publish,'$.files'),json_extract(NEW.publish,'$.created'),json_extract(NEW.publish,'$.source'));
 UPDATE panel SET live=last_insert_rowid(), publish=NULL,draft=NULL WHERE id=1;
END;
