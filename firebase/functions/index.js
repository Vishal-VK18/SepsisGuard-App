"use strict";
const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { getFirestore, FieldValue } = require("firebase-admin/firestore");
const timestamp = () => FieldValue.serverTimestamp();
const { onCall, HttpsError } = require("firebase-functions/v2/https");

const { randomUUID } = require("node:crypto");
initializeApp();
const db = getFirestore();
const user = (id) => db.doc("users/" + id);
const person = (id) => db.doc("patients/" + id);
function ensure(ok, reason = "permission-denied") {
  if (!ok) throw new HttpsError(reason, "Request denied");
}
function text(v, max = 100) {
  return typeof v === "string" && v.trim().length > 0 && v.length <= max;
}
function id(v) {
  ensure(text(v, 160) && /^[a-zA-Z0-9_-]+$/.test(v), "invalid-argument");
  return v;
}
function endpoint(fn, verified = true) {
  return onCall(
    { enforceAppCheck: process.env.ENFORCE_APP_CHECK === "true" },
    async (req) => {
      ensure(req.auth && (!verified || req.auth.token.email_verified === true));
      ensure(req.data && (!req.data.uid || req.data.uid === req.auth.uid));
      return fn(req.auth.uid, req.data, req.auth.token);
    },
  );
}
function audit(tx, actor, action, target) {
  tx.create(db.collection("audit").doc(), {
    actor,
    action,
    target,
    at: Date.now(),
  });
}
exports.register = endpoint(async (uid, d, token) => {
  ensure(
    text(token.email, 320) &&
      typeof d.contact === "string" &&
      d.contact.length <= 20,
  );
  ensure(
    text(d.name) &&
      d.privacy === true &&
      ["Patient", "Nurse"].includes(d.request),
  );
  const nurse = d.request === "Nurse";
  ensure(
    nurse
      ? text(d.staff) && text(d.hospital)
      : text(d.dob, 10) &&
          /^\d{4}-\d{2}-\d{2}$/.test(d.dob) &&
          Date.parse(d.dob) < Date.now(),
  );
  ensure(
    [d.hospital, d.staff, d.dob, d.contact].every(
      (v) => typeof v === "string" && v.length <= 100,
    ),
  );
  await db.runTransaction(async (tx) => {
    ensure(!(await tx.get(user(uid))).exists, "already-exists");
    tx.create(user(uid), {
      role: nurse ? "pending" : "patient",
      name: d.name,
      hospital: d.hospital,
      uid,
      email: token.email,
      requestedRole: d.request,
      epoch: 0,
      ...(nurse
        ? { staff: d.staff }
        : { contact: d.contact, dob: d.dob, patientId: uid }),
      createdAt: timestamp(),
      updatedAt: timestamp(),
      consented: timestamp(),
      sharing: false,
      team: {},
    });
    if (!nurse)
      tx.create(person(uid), {
        patientId: uid,
        ownerUid: uid,
        name: d.name,
        createdAt: timestamp(),
        updatedAt: timestamp(),
      });
    else
      tx.create(db.doc("nurseRequests/" + uid), {
        nurseUid: uid,
        requestedHospital: d.hospital,
        staffId: d.staff,
        status: "pending",
        requestedAt: timestamp(),
      });
  });
  return { ok: true };
}, false);
exports.administer = endpoint(async (uid, d, token) => {
  ensure(token.admin === true);
  return require("./administration").administer(db, getAuth(), uid, d);
});
exports.profile = endpoint(async (uid, d, token) => {
  await db.runTransaction(async (tx) => {
    const p = (await tx.get(user(uid))).data();
    ensure(p);
    if (d.deletion === true) {
      ensure(token.auth_time * 1000 > Date.now() - 300000);
      tx.set(db.doc("deletionRequests/" + uid), { requestedAt: timestamp() });
    } else if (text(d.name)) {
      ensure(["patient", "nurse"].includes(p.role));
      tx.update(user(uid), { name: d.name, updatedAt: timestamp() });
      if (p.role === "patient")
        tx.update(person(uid), { name: d.name, updatedAt: timestamp() });
    } else {
      ensure(p.role === "patient" && typeof d.sharing === "boolean");
      if (!d.sharing) {
        for (const member of Object.keys(p.team || {}))
          tx.delete(user(member).collection("assigned").doc(uid));
      }
      tx.update(user(uid), {
        sharing: d.sharing,
        updatedAt: timestamp(),
        ...(!d.sharing ? { team: {}, epoch: FieldValue.increment(1) } : {}),
      });
    }
    audit(tx, uid, d.deletion ? "deletion" : "profile", uid);
  });
  return { ok: true };
});
exports.token = endpoint(async (uid, d) => {
  const installation = id(d.installation);
  ensure(installation.length === 36);
  const ref = user(uid).collection("tokens").doc(installation);
  const device = db.doc("installations/" + installation);
  await db.runTransaction(async (tx) => {
    const previous = (await tx.get(device)).data()?.uid;
    if (d.remove) {
      tx.delete(ref);
      if (previous === uid) tx.delete(device);
    } else {
      ensure(text(d.token, 4096));
      ensure(
        ["patient", "nurse"].includes((await tx.get(user(uid))).data()?.role),
      );
      if (previous && previous !== uid)
        tx.delete(user(previous).collection("tokens").doc(installation));
      tx.set(ref, {
        ownerUid: uid,
        platform: d.platform === "ios" ? "ios" : "android",
        token: d.token,
        updatedAt: timestamp(),
      });
      tx.set(device, { uid });
    }
  });
  return { ok: true };
});
exports.staffAction = endpoint(async (uid, d) => {
  const pid = id(d.patient),
    at = Date.now();
  await db.runTransaction(async (tx) => {
    const [nurse, assignment, p] = await tx.getAll(
      user(uid),
      user(uid).collection("assigned").doc(pid),
      user(pid),
    );
    ensure(
      nurse.data()?.role === "nurse" &&
        assignment.data()?.active === true &&
        assignment.data().nurseUid === uid &&
        assignment.data().patientId === pid &&
        assignment.data().hospitalId === nurse.data().hospitalId &&
        p.data()?.hospitalId === nurse.data().hospitalId &&
        assignment.data().epoch === p.data().epoch &&
        p.data()?.sharing === true,
    );
    if (d.action === "note") {
      ensure(text(d.text, 1000));
      tx.create(person(pid).collection("notes").doc(), {
        text: d.text,
        received: at,
        actor: uid,
      });
    } else {
      const ref = person(pid).collection("alerts").doc(id(d.id));
      const a = (await tx.get(ref)).data();
      if (d.action === "ack") {
        ensure(a?.status === "active", "failed-precondition");
        tx.update(ref, { status: "acknowledged", ackAt: at, ackBy: uid });
      } else {
        ensure(
          d.action === "resolve" && a?.status === "acknowledged",
          "failed-precondition",
        );
        tx.update(ref, { status: "resolved", resolvedAt: at, resolvedBy: uid });
      }
      tx.create(ref.collection("events").doc(), {
        action: d.action,
        actor: uid,
        at,
      });
    }
    audit(tx, uid, d.action, pid);
  });
  return { ok: true };
});
const limits = {
  hr: [1, 300],
  spo2: [0, 100],
  temp: [-50, 150],
  rr: [1, 300],
  battery: [0, 100],
  angle: [-360, 360],
  ax: [-200, 200],
  ay: [-200, 200],
  az: [-200, 200],
  gx: [-100, 100],
  gy: [-100, 100],
  gz: [-100, 100],
  red: [0, 1e7],
  ir: [0, 1e7],
  voltage: [0, 10],
};
function clean(uid, row, at) {
  ensure(
    row.patient === uid &&
      Number.isSafeInteger(row.received) &&
      row.received > 0 &&
      row.received <= at + 30000,
  );
  const v = {
    id: id(row.id),
    patient: uid,
    device: id(row.device),
    session: id(row.session),
    received: row.received,
    cloud: at,
    connected: !row.technical,
  };
  if (row.technical) {
    ensure(
      [
        "Watch disconnected",
        "Monitoring interrupted",
        "Monitoring ended",
      ].includes(row.technical),
    );
    v.technical = row.technical;
  } else {
    ensure(
      row.v === 1 &&
        Number.isSafeInteger(row.seq) &&
        row.seq >= 0 &&
        row.id === [row.device, id(row.boot), row.seq].join("_"),
    );
    v.seq = row.seq;
    if (
      Number.isSafeInteger(row.sessionStarted) &&
      row.sessionStarted <= row.received
    )
      v.sessionStarted = row.sessionStarted;
    for (const [k, [lo, hi]] of Object.entries(limits)) {
      const x = row[k];
      if (x == null) continue;
      ensure(Number.isFinite(x) && x >= lo && x <= hi);
      v[k] = x;
    }
    for (const k of [
      "tmp",
      "max",
      "mpu",
      "signal",
      "firmware",
      "position",
      "alert",
      "buzzer",
    ])
      if (row[k] != null) {
        ensure(text(row[k], 40));
        v[k] = row[k];
      }
    if (row.capture != null) {
      ensure(
        Number.isSafeInteger(row.capture) &&
          row.capture > 0 &&
          row.capture <= row.received + 5000,
      );
      v.capture = row.capture;
    }
    if (v.tmp && v.tmp !== "OK") delete v.temp;
    if (v.max && v.max !== "OK") {
      delete v.hr;
      delete v.spo2;
    }
    if (v.mpu && v.mpu !== "OK")
      for (const k of [
        "rr",
        "position",
        "angle",
        "ax",
        "ay",
        "az",
        "gx",
        "gy",
        "gz",
      ])
        delete v[k];
    if (row.lowBattery === true) v.lowBattery = true;
  }
  if (row.event) {
    ensure(
      ["WARNING", "DANGER"].includes(row.event)
        ? row.event === v.alert
        : row.event === v.technical ||
            (row.event === "Low battery" && v.lowBattery) ||
            (row.event === "Poor signal" && v.signal === "poor") ||
            ["max", "mpu", "tmp"].some(
              (k) => v[k] && v[k] !== "OK" && row.event === k + " • " + v[k],
            ),
    );
    v.event = row.event;
  }
  return v;
}
exports.ingest = endpoint(async (uid, d) => {
  const at = Date.now();
  ensure(Array.isArray(d.rows) && d.rows.length > 0 && d.rows.length <= 20);
  const rows = Array.from(
    new Map(
      d.rows.map((r) => clean(uid, r, at)).map((r) => [r.id, r]),
    ).values(),
  ).sort((a, b) => a.received - b.received);
  const root = person(uid);
  await db.runTransaction(async (tx) => {
    const [profile, state, ...existing] = await tx.getAll(
      user(uid),
      root,
      ...rows.map((r) => root.collection("receipts").doc(r.id)),
    );
    ensure(profile.data()?.role === "patient");
    let latest = state.data()?.latest;
    const interval = Number(process.env.HISTORY_SECONDS || 60) * 1000;
    ensure(Number.isSafeInteger(interval) && interval > 0);
    const sampleId = (r) =>
      r.event ? r.id : "sample_" + Math.floor(r.received / interval);
    const samples = new Map();
    for (const [i, r] of rows.entries()) {
      if (!existing[i].exists && !r.technical) samples.set(sampleId(r), r);
    }
    if (samples.size) {
      const snapshot = await tx.getAll(
        ...Array.from(samples.keys(), (key) =>
          root.collection("readings").doc(key),
        ),
      );
      for (const old of snapshot) {
        const incoming = samples.get(old.id);
        if (!old.exists || old.data().received < incoming.received)
          tx.set(old.ref, { ...incoming, uploadedAt: timestamp() });
      }
    }
    for (const [i, r] of rows.entries()) {
      if (existing[i].exists) continue;
      tx.create(existing[i].ref, { at, expires: new Date(at + 90 * 86400000) });
      const historical =
        at - (r.capture ?? r.received) > 60000 ||
        r.received < (latest?.received || 0) ||
        r.event === "Monitoring ended";
      if (!latest || latest.received < r.received) latest = r;
      tx.set(
        root.collection("sessions").doc(r.session),
        { device: r.device, updated: at },
        { merge: true },
      );

      if (r.event) {
        const ref = root.collection("alerts").doc(r.id);
        tx.create(ref, {
          ...r,
          uploadedAt: timestamp(),
          source: r.technical ? "gateway" : "watch",
          severity:
            r.event === "DANGER"
              ? "critical"
              : r.event === "WARNING"
                ? "warning"
                : "technical",
          route: randomUUID(),
          status: historical ? "historical" : "active",
        });
        tx.create(ref.collection("events").doc("created"), {
          action: "created",
          actor: uid,
          at: timestamp(),
        });
      }
    }
    if (latest) tx.set(root, { latest }, { mergeFields: ["latest"] });
  });
  return { ok: true, at };
});
exports.dispatch = require("./compiled/dispatch").dispatch;
