const fs = require("node:fs");
const path = require("node:path");
const assert = require("node:assert/strict");

const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails
} = require("@firebase/rules-unit-testing");

const {
  doc,
  getDoc,
  setDoc,
  updateDoc,
  deleteDoc,
  writeBatch,
  serverTimestamp,
  Timestamp,
  setLogLevel
} = require("firebase/firestore");

setLogLevel("silent");

async function main() {
  const emulatorAddress = /^127\.0\.0\.1:(\d{1,5})$/.exec(
    process.env.FIRESTORE_EMULATOR_HOST || ""
  );
  if (!emulatorAddress || +emulatorAddress[1] < 1 || +emulatorAddress[1] > 65535) {
    throw new Error("Firestore emulator isolation failed.");
  }

  const env = await initializeTestEnvironment({
    projectId: "demo-rasd",
    firestore: {
      host: "127.0.0.1",
      port: Number(emulatorAddress[1]),
      rules: fs.readFileSync(
        path.resolve(__dirname, "../../firestore.rules"),
        "utf8"
      )
    }
  });

  let passed = 0;
  let failed = 0;

  async function test(name, action) {
    try {
      await action();
      passed++;
      console.log("PASS | " + name);
    } catch (error) {
      failed++;
      console.log("FAIL | " + name);
      console.log(String(error.message).slice(0, 650));
    }
  }

  const reportId = "W4CorrectionImages01";

  const ids = {
    accept: "A".repeat(20),
    reject: "B".repeat(20),
    reopen: "C".repeat(20),
    protected: "D".repeat(20),
    location: "E".repeat(20),
    legacy: "F".repeat(20),
    forged: "G".repeat(20)
  };

  const resolvedAt = Timestamp.fromMillis(2000);
  const confirmedAt = Timestamp.fromMillis(3000);

  const parent = {
    citizenId: "c1",
    cityId: "amman",
    reviewStatus: "approved",
    status: "resolved",
    category: "pothole",
    officialCategory: "pothole",
    priority: "medium",
    workStartedAt: Timestamp.fromMillis(1000),
    resolvedAt,
    citizenConfirmedAt: confirmedAt
  };

  const imageFields = id => ({
    hasImage: true,
    imageFormat: "jpg",
    imagePublicId: `rasd/corrections/${reportId}/${id}`
  });

  const clients = new Map();

  function db(uid) {
    if (!clients.has(uid)) {
      clients.set(
        uid,
        env.authenticatedContext(uid).firestore()
      );
    }

    return clients.get(uid);
  }

  const report = uid =>
    doc(db(uid), "reports", reportId);

  const request = (uid, id) =>
    doc(
      db(uid),
      "reports",
      reportId,
      "correctionRequests",
      id
    );

  const audit = (uid, id) =>
    doc(
      db(uid),
      "reports",
      reportId,
      "correctionRequests",
      id,
      "audit",
      "decision"
    );

  async function inspect(id) {
    let snapshot;
    await env.withSecurityRulesDisabled(async context => {
      const database = context.firestore();

      const parentRef = doc(
        database,
        "reports",
        reportId
      );

      const requestRef = doc(
        parentRef,
        "correctionRequests",
        id
      );

      const auditRef = doc(
        requestRef,
        "audit",
        "decision"
      );

      const [p, r, a] = await Promise.all([
        getDoc(parentRef),
        getDoc(requestRef),
        getDoc(auditRef)
      ]);

      snapshot = {
        parent: p.data(),
        request: r.data(),
        audit: a.data()
      };
    });
    return snapshot;
  }

  function decide(uid, id, options = {}) {
    const {
      decision = "accepted",
      note = null,
      reopen = false,
      includeAudit = true,
      includeParent = true,
      extra = {},
      auditExtra = {}
    } = options;

    const batch = writeBatch(db(uid));

    batch.update(request(uid, id), {
      status: decision,
      decisionReason: note,
      decidedBy: uid,
      decidedAt: serverTimestamp(),
      reopened: reopen,
      ...extra
    });

    if (reopen && includeParent) {
      batch.update(report(uid), {
        status: "in_progress",
        resolvedAt: null,
        citizenConfirmedAt: null,
        lastCorrectionRequestId: id
      });
    }

    if (includeAudit) {
      batch.set(audit(uid, id), {
        reportId,
        requestId: id,
        actorUid: uid,
        cityId: "amman",
        action: decision === "accepted"
          ? "correction_accepted"
          : "correction_rejected",
        createdAt: serverTimestamp(),

        oldValues: {
          requestStatus: "pending",
          complaintStatus: "resolved",
          resolvedAt,
          citizenConfirmedAt: confirmedAt
        },

        newValues: {
          requestStatus: decision,
          complaintStatus: reopen
            ? "in_progress"
            : "resolved",
          resolvedAt: reopen ? null : resolvedAt,
          citizenConfirmedAt: reopen ? null : confirmedAt,
          reopened: reopen,
          decisionReason: note
        },

        ...auditExtra
      });
    }

    return batch.commit();
  }

  function verifyImage(data, id) {
    assert.equal(data.hasImage, true);
    assert.equal(data.imageFormat, "jpg");

    assert.equal(
      data.imagePublicId,
      imageFields(id).imagePublicId
    );
  }

  try {
    console.log("\n===== WEEK 4 CORRECTION IMAGE RULES =====\n");

    await env.withSecurityRulesDisabled(async context => {
      const database = context.firestore();

      for (const [uid, cityId, accountStatus] of [
        ["e1", "amman", "active"],
        ["e2", "irbid", "active"],
        ["e3", "amman", "suspended"],
        ["e4", "amman", "inactive"]
      ]) {
        await setDoc(doc(database, "employees", uid), {
          role: "employee",
          cityId,
          accountStatus
        });
      }

      for (const uid of ["c1", "c2"]) {
        await setDoc(doc(database, "citizens", uid), {
          role: "citizen",
          accountStatus: "active"
        });
      }

      await setDoc(
        doc(database, "reports", reportId),
        parent
      );

      for (const [name, id] of Object.entries(ids)) {
        if (name === "forged") continue;

        const data = {
          reportId,
          citizenId: "c1",
          reasonType: name === "location"
            ? "incorrect_location"
            : "incorrect_status",
          reason: "The complaint remains unresolved.",
          status: "pending",
          createdAt: Timestamp.fromMillis(4000)
        };

        if (name !== "legacy") {
          Object.assign(data, imageFields(id));
        }

        await setDoc(
          doc(
            database,
            "reports",
            reportId,
            "correctionRequests",
            id
          ),
          data
        );
      }
    });

    console.log("===== ACCESS CONTROL =====");

    await test("Owner reads image correction", () =>
      assertSucceeds(getDoc(request("c1", ids.accept)))
    );

    await test("Other citizen cannot read correction", () =>
      assertFails(getDoc(request("c2", ids.accept)))
    );

    await test("Same-city employee reads correction", () =>
      assertSucceeds(getDoc(request("e1", ids.accept)))
    );

    await test("Cross-city employee cannot read correction", () =>
      assertFails(getDoc(request("e2", ids.accept)))
    );

    await test("Suspended employee cannot read correction", () =>
      assertFails(getDoc(request("e3", ids.accept)))
    );

    console.log("\n===== IMAGE METADATA SECURITY =====");

    await test("Citizen cannot forge image metadata", () =>
      assertFails(setDoc(request("c1", ids.forged), {
        reportId,
        citizenId: "c1",
        reasonType: "other",
        reason: "Test correction",
        status: "pending",
        createdAt: serverTimestamp(),
        ...imageFields(ids.forged)
      }))
    );

    await test("Citizen cannot replace image", () =>
      assertFails(updateDoc(request("c1", ids.protected), {
        imagePublicId: "rasd/unauthorized/image"
      }))
    );

    await test("Employee cannot replace image during decision", () =>
      assertFails(decide("e1", ids.protected, {
        extra: {imagePublicId: "rasd/unauthorized/image"}
      }))
    );

    await test("Employee cannot remove image metadata", () =>
      assertFails(decide("e1", ids.protected, {
        extra: {
          hasImage: false,
          imageFormat: null,
          imagePublicId: null
        }
      }))
    );

    await test("Employee cannot modify original reason", () =>
      assertFails(decide("e1", ids.protected, {
        extra: {reason: "Modified reason"}
      }))
    );

    await test("Employee cannot delete correction", () =>
      assertFails(deleteDoc(request("e1", ids.protected)))
    );

    console.log("\n===== DECISION SECURITY =====");

    await test("Citizen cannot decide correction", () =>
      assertFails(decide("c1", ids.protected))
    );

    await test("Cross-city decision denied", () =>
      assertFails(decide("e2", ids.protected))
    );

    await test("Suspended employee decision denied", () =>
      assertFails(decide("e3", ids.protected))
    );

    await test("Inactive employee decision denied", () =>
      assertFails(decide("e4", ids.protected))
    );

    await test("Decision without audit denied", () =>
      assertFails(decide("e1", ids.protected, {
        includeAudit: false
      }))
    );

    await test("Forged audit actor denied", () =>
      assertFails(decide("e1", ids.protected, {
        auditExtra: {actorUid: "e2"}
      }))
    );

    await test("Rejection without reason denied", () =>
      assertFails(decide("e1", ids.protected, {
        decision: "rejected"
      }))
    );

    await test("Blank rejection reason denied", () =>
      assertFails(decide("e1", ids.protected, {
        decision: "rejected",
        note: "   "
      }))
    );

    await test("Oversized rejection reason denied", () =>
      assertFails(decide("e1", ids.protected, {
        decision: "rejected",
        note: "x".repeat(501)
      }))
    );

    await test("Denied writes leave no partial changes", async () => {
      const result = await inspect(ids.protected);

      assert.equal(result.request.status, "pending");
      assert.equal(result.audit, undefined);
      assert.equal(result.parent.status, "resolved");

      verifyImage(result.request, ids.protected);
    });

    console.log("\n===== ACCEPTANCE =====");

    await test("Employee accepts image correction", () =>
      assertSucceeds(decide("e1", ids.accept))
    );

    await test("Acceptance preserves image and audit", async () => {
      const result = await inspect(ids.accept);

      assert.equal(result.request.status, "accepted");
      assert.equal(result.request.decidedBy, "e1");
      assert.equal(result.request.reopened, false);
      assert.equal(result.audit.action, "correction_accepted");
      assert.equal(result.audit.actorUid, "e1");
      assert.equal(result.audit.requestId, ids.accept);
      assert.equal(result.parent.status, "resolved");

      verifyImage(result.request, ids.accept);

      assert.ok(
        result.request.decidedAt.isEqual(result.audit.createdAt)
      );
    });

    await test("Duplicate decision denied", () =>
      assertFails(decide("e1", ids.accept))
    );

    await test("Existing audit cannot be edited", () =>
      assertFails(updateDoc(audit("e1", ids.accept), {
        action: "correction_rejected"
      }))
    );

    await test("Existing audit cannot be deleted", () =>
      assertFails(deleteDoc(audit("e1", ids.accept)))
    );

    console.log("\n===== REJECTION =====");

    await test("Employee rejects with mandatory reason", () =>
      assertSucceeds(decide("e1", ids.reject, {
        decision: "rejected",
        note: "Evidence does not support the correction."
      }))
    );

    await test("Rejection preserves image and audit", async () => {
      const result = await inspect(ids.reject);

      assert.equal(result.request.status, "rejected");

      assert.equal(
        result.request.decisionReason,
        "Evidence does not support the correction."
      );

      assert.equal(result.audit.action, "correction_rejected");

      assert.equal(
        result.audit.newValues.decisionReason,
        result.request.decisionReason
      );

      assert.equal(result.parent.status, "resolved");

      verifyImage(result.request, ids.reject);
    });

    console.log("\n===== LEGACY COMPATIBILITY =====");

    await test("Legacy correction without image accepted", () =>
      assertSucceeds(decide("e1", ids.legacy))
    );

    await test("Legacy document remains image-free", async () => {
      const result = await inspect(ids.legacy);

      assert.equal(result.request.status, "accepted");
      assert.equal(result.request.hasImage, undefined);
      assert.equal(result.request.imagePublicId, undefined);
      assert.equal(result.audit.action, "correction_accepted");
    });

    console.log("\n===== REOPENING =====");

    await test("Location correction cannot reopen complaint", () =>
      assertFails(decide("e1", ids.location, {
        reopen: true
      }))
    );

    await test("Rejected correction cannot reopen complaint", () =>
      assertFails(decide("e1", ids.reopen, {
        decision: "rejected",
        note: "Not eligible",
        reopen: true
      }))
    );

    await test("Reopening without parent update denied", () =>
      assertFails(decide("e1", ids.reopen, {
        reopen: true,
        includeParent: false
      }))
    );

    await test("Eligible correction reopens complaint atomically", () =>
      assertSucceeds(decide("e1", ids.reopen, {
        reopen: true
      }))
    );

    await test("Reopening preserves evidence and history", async () => {
      const result = await inspect(ids.reopen);

      assert.equal(result.parent.status, "in_progress");
      assert.equal(result.parent.resolvedAt, null);
      assert.equal(result.parent.citizenConfirmedAt, null);

      assert.equal(
        result.parent.lastCorrectionRequestId,
        ids.reopen
      );

      assert.equal(result.parent.category, "pothole");
      assert.equal(result.parent.officialCategory, "pothole");
      assert.equal(result.parent.priority, "medium");

      assert.equal(result.request.status, "accepted");
      assert.equal(result.request.reopened, true);

      verifyImage(result.request, ids.reopen);

      assert.equal(result.audit.action, "correction_accepted");

      assert.equal(
        result.audit.oldValues.complaintStatus,
        "resolved"
      );

      assert.equal(
        result.audit.newValues.complaintStatus,
        "in_progress"
      );

      assert.equal(result.audit.newValues.reopened, true);

      assert.ok(
        result.audit.oldValues.resolvedAt.isEqual(resolvedAt)
      );

      assert.ok(
        result.audit.oldValues.citizenConfirmedAt.isEqual(confirmedAt)
      );
    });

    console.log("\n===== FINAL RESULTS =====");
    console.log("Passed:", passed);
    console.log("Failed:", failed);
    console.log("Total:", passed + failed);

    if (failed > 0) {
      process.exitCode = 1;
      console.log("CORRECTION IMAGE RULES: FAILED");
    } else {
      console.log("CORRECTION IMAGE RULES: PASS");
    }

  } finally {
    await env.cleanup();
  }
}

main().catch(error => {
  console.error("TEST ERROR:", error.message);
  process.exitCode = 1;
});
