"use strict";
const { FieldValue } = require("firebase-admin/firestore");
const { HttpsError } = require("firebase-functions/v2/https");
const required = (condition) => {
  if (!condition)
    throw new HttpsError(
      "failed-precondition",
      "Check account status, email verification, consent and hospital membership.",
    );
};
const id = (v) => typeof v === "string" && /^[a-zA-Z0-9_-]{1,128}$/.test(v);
const label = (v) =>
  typeof v === "string" && v.trim().length > 0 && v.length <= 100;
const at = () => FieldValue.serverTimestamp();
async function administer(db, auth, actor, input) {
  const { action, nurse, patient, ward, bed } = input;
  const hospitalId = input.hospitalId;
  required(id(nurse));
  const staff = db.doc("users/" + nurse),
    request = db.doc("nurseRequests/" + nurse);
  if (["approve", "assign"].includes(action)) {
    const member = await auth.getUser(nurse);
    required(member.emailVerified && !member.disabled);
    if (action === "assign") {
      required(id(patient));
      const owner = await auth.getUser(patient);
      required(owner.emailVerified && !owner.disabled);
    }
  }
  const revokeStaff = action === "revoke" && !patient;
  // Block access first. Roster cleanup can then resume safely after interruption.
  if (revokeStaff) {
    await db.runTransaction(async (tx) => {
      const n = (await tx.get(staff)).data();
      required(n && ["nurse", "revoked"].includes(n.role));
      if (n.role === "revoked") return;
      tx.update(staff, { role: "revoked", updatedAt: at() });
      tx.set(
        db.doc("nurses/" + nurse),
        { approvalStatus: "revoked", revokedAt: at() },
        { merge: true },
      );
      tx.set(request, { status: "revoked", reviewedAt: at() }, { merge: true });
      tx.create(db.collection("audit").doc(), {
        actor,
        action,
        nurse,
        at: at(),
      });
    });
  }
  let more;
  do {
    more = await db.runTransaction(async (tx) => {
      const [staffSnap, requestSnap] = await tx.getAll(staff, request);
      const n = staffSnap.data();
      required(n);
      const audit = (pid) =>
        tx.create(db.collection("audit").doc(), {
          actor,
          action,
          nurse,
          patient: pid || null,
          at: at(),
        });
      if (action === "approve" || action === "reject") {
        required(
          n.role === "pending" && requestSnap.data()?.status === "pending",
        );
        const approve = action === "approve";
        if (approve) required(id(hospitalId) && label(ward));
        const status = approve ? "approved" : "rejected";
        tx.update(request, { status, reviewedBy: actor, reviewedAt: at() });
        tx.update(staff, {
          role: approve ? "nurse" : "rejected",
          updatedAt: at(),
          ...(approve
            ? { ward, hospitalId, hospital: input.hospital || hospitalId }
            : {}),
        });
        tx.set(db.doc("nurses/" + nurse), {
          nurseUid: nurse,
          staffId: n.staff,
          approvalStatus: status,
          createdAt: at(),
          ...(approve ? { approvedAt: at(), hospitalId } : {}),
        });
        audit();
        return;
      }
      required(
        n.role === (revokeStaff ? "revoked" : "nurse") && id(n.hospitalId),
      );
      if (action === "assign") {
        required(
          label(ward) &&
            label(bed) &&
            id(patient) &&
            hospitalId === n.hospitalId,
        );
        const owner = db.doc("users/" + patient),
          root = db.doc("patients/" + patient);
        const [p, record] = await tx.getAll(owner, root);
        const data = p.data();
        required(
          data?.role === "patient" &&
            data.sharing === true &&
            record.data()?.ownerUid === patient,
        );
        required(
          (!data.hospitalId || data.hospitalId === hospitalId) &&
            (!record.data().hospitalId ||
              record.data().hospitalId === hospitalId),
        );
        const team = { ...data.team, [nurse]: n.name };
        required(Object.keys(team).length <= 50);
        tx.update(owner, {
          team,
          hospitalId,
          hospital: n.hospital,
          updatedAt: at(),
        });
        tx.update(root, {
          hospitalId,
          ward,
          bed,
          team: Object.values(team),
          updatedAt: at(),
        });
        tx.set(staff.collection("assigned").doc(patient), {
          patientId: patient,
          nurseUid: nurse,
          hospitalId,
          epoch: data.epoch,
          active: true,
          assignedAt: at(),
        });
        audit(patient);
        return;
      }
      required(action === "remove" || action === "revoke");
      required(revokeStaff || id(patient));
      const grants = revokeStaff
        ? (
            await tx.get(
              staff
                .collection("assigned")
                .where("active", "==", true)
                .limit(100),
            )
          ).docs
        : [await tx.get(staff.collection("assigned").doc(patient))];

      const owners = grants.length
        ? await tx.getAll(...grants.map((g) => db.doc("users/" + g.id)))
        : [];
      for (const [i, g] of grants.entries()) {
        if (!g.exists) continue;
        const p = owners[i].data();
        if (
          p &&
          p.epoch === g.data().epoch &&
          Object.hasOwn(p.team || {}, nurse)
        ) {
          const team = { ...p.team };
          delete team[nurse];
          tx.update(owners[i].ref, { team, updatedAt: at() });
          tx.update(db.doc("patients/" + g.id), {
            team: Object.values(team),
            updatedAt: at(),
          });
        }
        tx.update(g.ref, { active: false, revokedAt: at() });
      }
      if (!revokeStaff) audit(patient);
      return revokeStaff && grants.length === 100;
    });
  } while (more);
  return { ok: true };
}
module.exports = { administer };
