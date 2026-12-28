import { onDocumentCreated } from "firebase-functions/v2/firestore";
import {
  getFirestore,
  FieldValue,
  DocumentReference,
  DocumentData,
} from "firebase-admin/firestore";
import { getMessaging, Message } from "firebase-admin/messaging";
import { createHash } from "node:crypto";

export function currentAlert(data: DocumentData | undefined, now: number) {
  if (
    !data ||
    data.status !== "active" ||
    typeof data.route !== "string" ||
    !/^[a-f0-9-]{36}$/.test(data.route)
  )
    return false;
  const t = data.capture ?? data.received;
  return (
    Number.isSafeInteger(t) &&
    t <= now + 5000 &&
    now - t < 60000 &&
    data.event !== "Monitoring ended"
  );
}

// Only the event handle travels outside the authenticated data channel.
export async function deliver(
  ref: DocumentReference,
  pid: string,
  send: (message: Message) => Promise<string>,
) {
  const db = getFirestore(),
    owner = db.doc("users/" + pid);
  const [profile, alert] = await Promise.all([owner.get(), ref.get()]);
  const p = profile.data();
  if (!p?.sharing || !p.hospitalId || !currentAlert(alert.data(), Date.now()))
    return;
  await Promise.all(
    Object.keys(p.team || {}).map(async (uid) => {
      const staff = db.doc("users/" + uid),
        grant = staff.collection("assigned").doc(pid);
      const tokens = await staff.collection("tokens").get();
      for (const token of tokens.docs) {
        const target = token.data().token;
        if (typeof target !== "string" || !target) continue;
        const receipt = ref
          .collection("delivery")
          .doc(createHash("sha256").update(target).digest("hex"));
        const payload = await db.runTransaction(async (tx) => {
          const [n, g, pr, a, t, previous] = await tx.getAll(
            staff,
            grant,
            owner,
            ref,
            token.ref,
            receipt,
          );
          const member = n.data(),
            assignment = g.data(),
            patient = pr.data(),
            event = a.data();
          if (
            previous.exists ||
            !currentAlert(event, Date.now()) ||
            event?.patient !== pid ||
            member?.role !== "nurse" ||
            !patient?.sharing ||
            !patient.team?.[uid] ||
            !patient.hospitalId ||
            patient.hospitalId !== member.hospitalId ||
            assignment?.active !== true ||
            assignment.nurseUid !== uid ||
            assignment.patientId !== pid ||
            assignment.hospitalId !== patient.hospitalId ||
            assignment.epoch !== patient.epoch ||
            t.data()?.token !== target ||
            t.data()?.ownerUid !== uid
          )
            return;
          tx.create(receipt, {
            attempted: FieldValue.serverTimestamp(),
            ownerUid: uid,
          });
          return event;
        });
        if (!payload || !currentAlert(payload, Date.now())) continue;
        const expiry = (payload.capture ?? payload.received) + 60000;
        try {
          const accepted = await send({
            token: target,
            notification: {
              title: "SepsisGuard Alert",
              body: "A monitoring alert requires your attention. Open SepsisGuard to review.",
            },
            data: { event: payload.route },
            android: {
              priority: "high",
              ttl: Math.max(0, expiry - Date.now()),
              notification: {
                channelId: "monitor",
                visibility: "private",
                tag: payload.route,
              },
            },
            apns: {
              headers: {
                "apns-expiration": String(Math.floor(expiry / 1000)),
                "apns-collapse-id": payload.route,
              },
              payload: { aps: { sound: "default" } },
            },
          });
          await receipt.update({
            accepted,
            acceptedAt: FieldValue.serverTimestamp(),
          });
        } catch (error) {
          await receipt.update({ failedAt: FieldValue.serverTimestamp() });
          if (
            (error as { code?: string }).code ===
            "messaging/registration-token-not-registered"
          ) {
            await db.runTransaction(async (tx) => {
              if ((await tx.get(token.ref)).data()?.token === target)
                tx.delete(token.ref);
            });
          }
        }
      }
    }),
  );
}
export const dispatch = onDocumentCreated(
  {
    document: "patients/{pid}/alerts/{event}",
    region: "asia-south1",
    retry: false,
  },
  async (e) => {
    // FCM has no local transport. Never send emulator fixtures to live devices.
    if (process.env.FUNCTIONS_EMULATOR || process.env.FIRESTORE_EMULATOR_HOST)
      return;
    if (e.data)
      await deliver(e.data.ref, e.params.pid, (m) => getMessaging().send(m));
  },
);
