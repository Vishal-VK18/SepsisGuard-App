"use strict";
const { initializeApp, applicationDefault } = require("firebase-admin/app");
const { getFirestore } = require("firebase-admin/firestore");
const { getAuth } = require("firebase-admin/auth");
const { administer } = require("./administration");
const { parseArgs } = require("node:util");
// Require an explicit target matching the locally configured Android app.
const { project_info } = require("../../android/app/google-services.json");
const projectId = project_info.project_id;
if (!projectId) throw Error("Missing local Firebase project ID");
async function main() {
  const { values, positionals } = parseArgs({
    allowPositionals: true,
    options: Object.fromEntries(
      [
        "project",
        "nurse",
        "patient",
        "ward",
        "bed",
        "hospitalId",
        "hospital",
        "operator",
      ].map((k) => [k, { type: "string" }]),
    ),
  });
  const [action] = positionals;
  if (
    values.project !== projectId ||
    positionals.length !== 1 ||
    !values.operator ||
    !["list", "approve", "reject", "revoke", "assign", "remove"].includes(
      action,
    ) ||
    (action === "revoke" && values.patient)
  )
    throw Error("Invalid arguments");
  if (
    process.env.FIRESTORE_EMULATOR_HOST ||
    process.env.FIREBASE_AUTH_EMULATOR_HOST
  )
    throw Error("Emulator environment must be cleared for operator CLI");
  const app = initializeApp({ projectId, credential: applicationDefault() });
  const db = getFirestore(app),
    auth = getAuth(app);
  if (action === "list") {
    const list = await db
      .collection("nurseRequests")
      .where("status", "==", "pending")
      .orderBy("requestedAt")
      .get();
    for (const entry of list.docs) {
      const u = await auth.getUser(entry.id);
      console.log(
        JSON.stringify({
          uid: entry.id,
          verified: u.emailVerified,
          hospital: entry.data().requestedHospital,
          staff: entry.data().staffId,
        }),
      );
    }
    return;
  }
  await administer(db, auth, "operator:" + values.operator, {
    ...values,
    action,
  });
  console.log("Committed and audited", action);
}
main().catch((e) => {
  console.error(
    "Operation not completed. Check trusted credentials, arguments, verification and assignment prerequisites.",
    e.code || "",
  );
  process.exitCode = 1;
});
