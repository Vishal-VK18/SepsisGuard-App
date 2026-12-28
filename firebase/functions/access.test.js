const { test, before, after } = require("node:test");
const assert = require("node:assert/strict");
const {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} = require("@firebase/rules-unit-testing");
const { doc, getDoc, setDoc, deleteDoc } = require("firebase/firestore");
const fs = require("node:fs");
let env;
const projectId = process.env.GCLOUD_PROJECT;
if (!projectId) throw Error("Run via Firebase emulators:exec with --project");
if (
  process.env.FIRESTORE_EMULATOR_HOST !== "127.0.0.1:8080" ||
  process.env.FIREBASE_AUTH_EMULATOR_HOST !== "127.0.0.1:9099"
)
  throw Error("Both local emulators are required");
before(async () => {
  env = await initializeTestEnvironment({
    projectId,
    firestore: { rules: fs.readFileSync("../firestore.rules", "utf8") },
  });
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    for (const [path, data] of Object.entries({
      "users/p": { role: "patient", sharing: true, hospitalId: "h", epoch: 0 },
      "users/q": { role: "patient" },
      "users/n": { role: "nurse", hospitalId: "h" },
      "users/w": { role: "pending" },
      "users/n/assigned/p": {
        patientId: "p",
        nurseUid: "n",
        active: true,
        hospitalId: "h",
        epoch: 0,
      },
      "patients/p": {},
      "patients/q": {},
      "patients/p/alerts/a": { status: "active" },
      "patients/p/notes/b": {},
    }))
      await setDoc(doc(db, path), data);
  });
});
after(async () => env?.cleanup());
const as = (uid, verified = true) =>
  env.authenticatedContext(uid, { email_verified: verified }).firestore();
test("ownership, verification, impersonation and defaults", async () => {
  const p = as("p");
  await assertSucceeds(getDoc(doc(p, "patients/p")));
  await assertFails(getDoc(doc(p, "patients/q")));
  await assertFails(getDoc(doc(p, "patients/p/notes/b")));
  await assertFails(getDoc(doc(as("p", false), "patients/p")));
  await assertFails(
    getDoc(doc(env.unauthenticatedContext().firestore(), "patients/p")),
  );
  await assertFails(
    setDoc(doc(p, "users/p"), { role: "nurse", hospitalId: "h" }),
  );
  await assertFails(
    setDoc(doc(p, "patients/p/alerts/x"), { status: "active" }),
  );
});
test("assigned staff only, client acknowledgement denied", async () => {
  const n = as("n");
  await assertSucceeds(getDoc(doc(n, "patients/p/alerts/a")));
  await assertSucceeds(getDoc(doc(n, "patients/p/notes/b")));
  await assertFails(getDoc(doc(n, "patients/q")));
  await assertFails(getDoc(doc(as("w"), "patients/p")));
  await assertFails(
    setDoc(doc(n, "patients/p/alerts/a"), { status: "acknowledged" }),
  );
  await assertFails(setDoc(doc(n, "users/n/assigned/q"), {}));
});
test("transactional acknowledgement, resolution and revocation", async () => {
  process.env.GCLOUD_PROJECT = projectId;
  const api = require("./index.js");
  const execute = (uid, action) =>
    api.staffAction.run({
      auth: { uid, token: { email_verified: true } },
      data: { patient: "p", id: "a", action },
    });
  await assert.rejects(execute("w", "ack"));
  await assert.rejects(execute("n", "resolve"));
  const results = await Promise.allSettled([
    execute("n", "ack"),
    execute("n", "ack"),
  ]);
  assert.equal(results.filter((r) => r.status === "fulfilled").length, 1);
  await execute("n", "resolve");
  const a = (await getDoc(doc(as("p"), "patients/p/alerts/a"))).data();
  assert.equal(a.ackBy, "n");
  assert.equal(a.status, "resolved");
  await env.withSecurityRulesDisabled((c) =>
    deleteDoc(doc(c.firestore(), "users/n/assigned/p")),
  );
  await assertFails(getDoc(doc(as("n"), "patients/p")));
  await assert.rejects(execute("n", "note"));
});
test("ingest rejects foreign rows, deduplicates and does not revive stale alerts", async () => {
  const api = require("./index.js");
  const row = {
    v: 1,
    patient: "p",
    session: "test",
    device: "SG-test",
    boot: "boot0001",
    seq: 1,
    id: "SG-test_boot0001_1",
    received: Date.now() - 120000,
    alert: "DANGER",
    event: "DANGER",
  };
  const upload = (r) =>
    api.ingest.run({
      auth: { uid: "p", token: { email_verified: true } },
      data: { rows: [r] },
    });
  await assert.rejects(upload({ ...row, patient: "q" }));
  await assert.rejects(upload({ ...row, spo2: 101 }));
  await upload(row);
  await upload(row);
  assert.equal(
    (await getDoc(doc(as("p"), "patients/p/alerts/" + row.id))).data().status,
    "historical",
  );
});
test("approval is privileged and patient sharing revocation removes access", async () => {
  const api = require("./index.js");
  await assert.rejects(
    api.administer.run({
      auth: { uid: "w", token: { email_verified: true } },
      data: { action: "approve", nurse: "w" },
    }),
  );
  await env.withSecurityRulesDisabled(async (c) => {
    await setDoc(doc(c.firestore(), "users/n/assigned/p"), {
      patientId: "p",
      nurseUid: "n",
      active: true,
      hospitalId: "h",
      epoch: 0,
    });
    await setDoc(doc(c.firestore(), "users/p"), {
      role: "patient",
      sharing: true,
      team: { n: "Test nurse" },
    });
  });
  await api.profile.run({
    auth: { uid: "p", token: { email_verified: true } },
    data: { sharing: false },
  });
  await assertFails(getDoc(doc(as("n"), "patients/p")));
  await assertFails(getDoc(doc(as("n"), "users/n/assigned/p")));
});
test("notification registration rotates per installation and follows account changes", async () => {
  const api = require("./index.js");
  const installation = "d14bd4ee-2755-42a1-80b0-673c8a4b6344";
  const update = (uid, token) =>
    api.token.run({
      auth: { uid, token: { email_verified: true } },
      data: { uid, installation, token, remove: !token },
    });
  await update("n", "fixture-one");
  await update("n", "fixture-two");
  const record = async (uid) => {
    let data;
    await env.withSecurityRulesDisabled(async (c) => {
      data = (
        await getDoc(
          doc(c.firestore(), "users/" + uid + "/tokens/" + installation),
        )
      ).data();
    });
    return data;
  };
  assert.equal((await record("n")).token, "fixture-two");
  await update("p", "fixture-new");
  assert.equal(await record("n"), undefined);
  await update("p", null);
  assert.equal(await record("p"), undefined);
});

test("out-of-order batches retain the newest live and minute sample", async () => {
  const api = require("./index.js");
  const start = Math.floor(Date.now() / 60000) * 60000 - 60000;
  const row = (seq) => ({
    patient: "p",
    session: "session",
    device: "SG-test",
    v: 1,
    seq,
    id: "SG-test_boot0100_" + seq,
    boot: "boot0100",
    received: start + seq * 1000,
    tmp: "ERROR",
    temp: 35,
  });
  const upload = (rows) =>
    api.ingest.run({
      auth: { uid: "p", token: { email_verified: true } },
      data: { rows },
    });
  await upload([row(30), row(30)]);
  await upload([row(10)]);
  const p = as("p");
  const latest = (await getDoc(doc(p, "patients/p"))).data().latest;
  assert.equal(latest.seq, 30);
  assert.equal(latest.temp, undefined);
  assert.equal(
    (
      await getDoc(
        doc(p, "patients/p/readings/sample_" + Math.floor(start / 60000)),
      )
    ).data().seq,
    30,
  );
});

const {
  writeBatch,
  serverTimestamp: at,
  updateDoc,
  runTransaction,
  collection,
  query,
  where,
  getDocs,
} = require("firebase/firestore");
const authSdk = require("firebase/auth");
const { initializeApp, deleteApp } = require("firebase/app");
const { randomUUID } = require("node:crypto");
const adminDb = () => require("firebase-admin/firestore").getFirestore();
const manage = (action, nurse, options = {}) =>
  require("./administration").administer(
    adminDb(),
    require("firebase-admin/auth").getAuth(),
    "operator:test",
    { action, nurse, ...options },
  );
async function signup(nurse = false) {
  const email = randomUUID() + "@example.test";
  const app = initializeApp({ projectId, apiKey: "emulator-only" }, email);
  try {
    const auth = authSdk.getAuth(app);
    authSdk.connectAuthEmulator(auth, "http://127.0.0.1:9099", {
      disableWarnings: true,
    });
    const password = randomUUID();
    const { user } = await authSdk.createUserWithEmailAndPassword(
      auth,
      email,
      password,
    );
    const uid = user.uid;
    const fire = require("firebase/firestore");
    const direct = fire.getFirestore(app);
    fire.connectFirestoreEmulator(direct, "127.0.0.1", 8080);
    const db = env
      .authenticatedContext(uid, { email, email_verified: false })
      .firestore();
    const batch = writeBatch(db);
    const name = "Fictional test";
    batch.set(doc(db, "users/" + uid), {
      uid,
      name,
      email,
      hospital: "Test",
      sharing: false,
      team: {},
      epoch: 0,
      createdAt: at(),
      updatedAt: at(),
      consented: at(),
      ...(nurse
        ? { role: "pending", requestedRole: "Nurse", staff: "TEST" }
        : {
            role: "patient",
            requestedRole: "Patient",
            dob: "1990-01-01",
            contact: "",
            patientId: uid,
          }),
    });
    if (nurse)
      batch.set(doc(db, "nurseRequests/" + uid), {
        nurseUid: uid,
        status: "pending",
        requestedHospital: "Test",
        staffId: "TEST",
        requestedAt: at(),
      });
    else
      batch.set(doc(db, "patients/" + uid), {
        ownerUid: uid,
        patientId: uid,
        name,
        createdAt: at(),
        updatedAt: at(),
      });
    await batch.commit();
    await assertFails(getDoc(doc(db, "users/" + uid)));
    if (nurse)
      await assert.rejects(
        manage("approve", uid, { hospitalId: "h", ward: "A" }),
      );
    const code = async () =>
      (
        await (
          await fetch(
            "http://127.0.0.1:9099/emulator/v1/projects/" +
              projectId +
              "/oobCodes",
          )
        ).json()
      ).oobCodes
        .filter((c) => c.email === email)
        .at(-1).oobCode;
    await authSdk.sendEmailVerification(user);
    await authSdk.applyActionCode(auth, await code());
    await user.reload();
    assert.equal(
      (await user.getIdTokenResult(true)).claims.email_verified,
      true,
    );
    await authSdk.reauthenticateWithCredential(
      user,
      authSdk.EmailAuthProvider.credential(email, password),
    );
    await authSdk.updatePassword(user, randomUUID());
    await authSdk.signOut(auth);
    assert.equal(auth.currentUser, null);
    await authSdk.sendPasswordResetEmail(auth, email);
    const next = randomUUID();
    await authSdk.confirmPasswordReset(auth, await code(), next);
    assert.equal(
      (await authSdk.signInWithEmailAndPassword(auth, email, next)).user.uid,
      uid,
    );
    assert.equal((await getDoc(doc(direct, "users/" + uid))).data().uid, uid);
    // Restore the emulator's signed session in a separate client instance.
    const restored = initializeApp(
      { projectId, apiKey: "emulator-only" },
      randomUUID(),
    );
    try {
      const other = authSdk.getAuth(restored);
      authSdk.connectAuthEmulator(other, "http://127.0.0.1:9099", {
        disableWarnings: true,
      });
      await authSdk.updateCurrentUser(other, auth.currentUser);
      assert.equal(
        (await other.currentUser.getIdTokenResult(true)).claims.user_id,
        uid,
      );
      await authSdk.signOut(other);
    } finally {
      await deleteApp(restored);
    }
    await authSdk.signOut(auth);
    await assertFails(fire.getDocFromServer(doc(direct, "users/" + uid)));
    return uid;
  } finally {
    await deleteApp(app);
  }
}
test("Auth emulator verification, password change/reset, sign out and linked profiles", async () => {
  const patient = await signup(),
    nurse = await signup(true);
  const p = as(patient),
    n = as(nurse);
  assert.equal(
    (await getDoc(doc(p, "patients/" + patient))).data().ownerUid,
    patient,
  );
  assert.equal(
    (await getDoc(doc(n, "nurseRequests/" + nurse))).data().status,
    "pending",
  );
  await assertFails(
    updateDoc(doc(n, "users/" + nurse), { role: "nurse", updatedAt: at() }),
  );
  await assertFails(getDoc(doc(n, "patients/" + patient)));
  await manage("reject", nurse);
  assert.equal(
    (await getDoc(doc(n, "users/" + nurse))).data().role,
    "rejected",
  );
  await assert.rejects(
    manage("approve", nurse, { hospitalId: "h", ward: "A" }),
  );
});
test("mobile writes, hospital isolation, audit events, private dispatch and revocation", async () => {
  const patient = await signup(),
    nurse = await signup(true);
  const p = as(patient),
    n = as(nurse),
    root = "patients/" + patient;
  const user = doc(p, "users/" + patient);
  const options = { hospitalId: "h", ward: "Test", bed: "1", patient };
  await manage("approve", nurse, { hospitalId: "h", ward: "Test" });
  await assert.rejects(manage("assign", nurse, options));
  await updateDoc(user, { sharing: true, updatedAt: at() });
  await assert.rejects(
    manage("assign", nurse, { ...options, hospitalId: "other" }),
  );
  await manage("assign", nurse, options);
  const roster = query(
    collection(n, "users/" + nurse + "/assigned"),
    where("active", "==", true),
    where("hospitalId", "==", "h"),
  );
  assert.equal((await getDocs(roster)).size, 1);
  await assertFails(getDoc(doc(as(nurse, false), root)));
  const received = Date.now(),
    base = { patient, device: "SG-test", received, connected: true };
  const sample = {
    ...base,
    id: "reading",
    session: "session",
    seq: 1,
    alert: "WARNING",
    event: "WARNING",
  };
  const route = randomUUID(),
    path = root + "/alerts/reading";
  await runTransaction(p, async (tx) => {
    for (const key of [
      "",
      "/readings/reading",
      "/alerts/reading",
      "/sessions/session",
      "/devices/SG-test",
    ])
      await tx.get(doc(p, root + key));
    tx.update(doc(p, root), { latest: sample, updatedAt: at() });
    tx.set(doc(p, root + "/readings/reading"), { ...sample, uploadedAt: at() });
    tx.set(doc(p, root + "/devices/SG-test"), { ...base, uploadedAt: at() });
    tx.set(doc(p, root + "/sessions/session"), {
      ...base,
      session: "session",
      startedAt: received,
      uploadedAt: at(),
    });
    tx.set(doc(p, path), {
      ...sample,
      route,
      severity: "warning",
      status: "active",
      source: "watch",
      uploadedAt: at(),
    });
    tx.set(doc(p, path + "/events/created"), {
      actor: patient,
      action: "created",
      at: at(),
    });
  });
  assert.equal((await getDoc(doc(n, root))).data().latest.id, "reading");
  await assertFails(
    updateDoc(doc(p, root), {
      latest: { ...sample, received: received - 1 },
      updatedAt: at(),
    }),
  );
  await assertFails(
    updateDoc(doc(p, root), {
      latest: { ...sample, received: received + 1, tmp: "ERROR", temp: 33 },
      updatedAt: at(),
    }),
  );
  const tokenPath = "users/" + nurse + "/tokens/" + randomUUID();
  await setDoc(doc(n, tokenPath), {
    ownerUid: nurse,
    platform: "android",
    token: "local-only",
    updatedAt: at(),
  });
  await assertFails(getDoc(doc(p, tokenPath)));
  await assertFails(getDoc(doc(n, tokenPath)));
  const { deliver } = require("./compiled/dispatch");
  const messages = [];
  const send = () =>
    deliver(adminDb().doc(path), patient, async (msg) => {
      messages.push(msg);
      return "emulated";
    });
  await Promise.all([send(), send()]);
  assert.equal(messages.length, 1);
  assert.deepEqual(messages[0].data, { event: route });
  assert(!JSON.stringify(messages[0]).includes(patient));
  const action = async (db, actor, ack) => {
    const batch = writeBatch(db),
      step = ack ? "ack" : "resolve";
    batch.update(
      doc(db, path),
      ack
        ? { status: "acknowledged", ackAt: at(), ackBy: actor }
        : { status: "resolved", resolvedAt: at(), resolvedBy: actor },
    );
    batch.set(doc(db, path + "/events/" + step), {
      actor,
      action: step,
      at: at(),
    });
    return batch.commit();
  };
  await assertFails(action(p, patient, true));
  await assertFails(action(n, nurse, false));
  await assertFails(
    updateDoc(doc(n, path), {
      status: "acknowledged",
      ackAt: at(),
      ackBy: nurse,
    }),
  );
  await action(n, nurse, true);
  await assertFails(action(n, nurse, true));
  await setDoc(doc(n, root + "/notes/n"), {
    actor: nurse,
    text: "Test",
    createdAt: at(),
    received,
  });
  await action(n, nurse, false);
  await assertFails(deleteDoc(doc(n, path + "/events/ack")));
  await deleteDoc(doc(n, tokenPath));
  await updateDoc(user, {
    sharing: false,
    epoch: 1,
    team: {},
    updatedAt: at(),
  });
  await updateDoc(user, { sharing: true, updatedAt: at() });
  await assertFails(getDoc(doc(n, root)));
  await manage("assign", nurse, options);
  await manage("remove", nurse, { patient });
  await assertFails(getDoc(doc(n, path)));
  await manage("assign", nurse, options);
  await manage("revoke", nurse);
  await manage("revoke", nurse);
  assert.equal(
    (
      await adminDb()
        .doc("users/" + nurse + "/assigned/" + patient)
        .get()
    ).data().active,
    false,
  );
  await assertFails(getDoc(doc(n, root)));
});
test("four queued warnings commit together and a disconnect clears live state", async () => {
  const uid = "queue";
  const db = as(uid);
  await adminDb().doc("users/" + uid).set({ role: "patient", name: "Fixture" });
  const root = "patients/" + uid;
  await adminDb().doc(root).set({ ownerUid: uid, name: "Fixture" });
  const batch = writeBatch(db);
  const received = Date.now() - 10;
  const common = { patient: uid, device: "SG-test", session: "test" };
  for (let seq = 0; seq < 4; seq++) {
    const id = "test_" + seq;
    const sample = {
      ...common, id, seq, received: received + seq, connected: true,
      signal: "poor", event: "Poor signal", max: "NO FINGER",
      tmp: "ERROR", mpu: "NOT FOUND", lowBattery: false,
    };
    if (seq === 3) batch.update(doc(db, root), { latest: sample, updatedAt: at() });
    batch.set(doc(db, root + "/readings/" + id), { ...sample, uploadedAt: at() });
    const path = root + "/alerts/" + id;
    batch.set(doc(db, path), {
      ...sample, route: randomUUID(), status: "active", source: "watch",
      severity: "technical", uploadedAt: at(),
    });
    batch.set(doc(db, path + "/events/created"), { actor: uid, action: "created", at: at() });
  }
  await batch.commit();
  const latest = {
    ...common, id: randomUUID(), received: Date.now(), connected: false,
    technical: "Watch disconnected", event: "Watch disconnected",
  };
  await updateDoc(doc(db, root), { latest, updatedAt: at() });
  assert.equal((await getDoc(doc(db, root))).data().latest.connected, false);
  await assertFails(updateDoc(doc(db, root), { ward: "forged", updatedAt: at() }));
});
test("linked profile edits and deletion requests require appropriate authorization", async () => {
  const uid = "profile";
  const db = as(uid);
  const user = "users/" + uid;
  const patient = "patients/" + uid;
  await adminDb().doc(user).set({ role: "patient", name: "Test", contact: "" });
  await adminDb().doc(patient).set({ name: "Test", ownerUid: uid });
  await assertFails(updateDoc(doc(db,user),{name:"Edit", updatedAt:at()}));
  const batch = writeBatch(db);
  batch.update(doc(db,user),{name:"Edit", contact:"", updatedAt:at()});
  batch.update(doc(db,patient),{name:"Edit", updatedAt:at()});
  await batch.commit();
  const request = (age) => {
    const client = env.authenticatedContext(uid,{
      email_verified:true, auth_time: Math.floor(Date.now()/1000) - age,
    }).firestore();
    return setDoc(doc(client,"deletionRequests/"+uid),{requestedAt:at()});
  };
  await assertFails(request(600));
  await request(0);
});
