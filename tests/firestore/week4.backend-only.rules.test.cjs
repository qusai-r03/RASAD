const fs = require("node:fs");
const path = require("node:path");
const assert = require("node:assert/strict");

const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require("@firebase/rules-unit-testing");

const {
  doc,
  collection,
  getDoc,
  getDocs,
  setDoc,
  updateDoc,
  deleteDoc,
  writeBatch,
  serverTimestamp,
  Timestamp,
  setLogLevel,
} = require("firebase/firestore");

setLogLevel("silent");

async function main() {
  const address = /^127\.0\.0\.1:(\d+)$/.exec(
    process.env.FIRESTORE_EMULATOR_HOST || ""
  );

  if (!address) {
    throw new Error("Local Firestore emulator required.");
  }

  const env = await initializeTestEnvironment({
    projectId: "demo-rasd",
    firestore: {
      host: "127.0.0.1",
      port: Number(address[1]),
      rules: fs.readFileSync(
        path.resolve(
          __dirname,
          "../../firestore.week4.backend-only.rules"
        ),
        "utf8"
      ),
    },
  });

  let passed = 0;

  async function check(name, action) {
    await action();
    passed++;
    console.log("PASS | " + name);
  }

  const rid = "Week4SecurityReport";
  const pid = "P".repeat(20);
  const cid = "C".repeat(20);
  const aid = "A".repeat(20);

  const started = Timestamp.fromMillis(1000);
  const resolved = Timestamp.fromMillis(2000);

  const base = {
    reportId: rid,
    citizenId: "c1",
    cityId: "amman",
    cityName: "Amman",
    areaId: null,
    areaName: null,
    reviewStatus: "approved",
    status: "resolved",
    category: "pothole",
    citizenSelectedCategory: "pothole",
    aiPredictedCategory: null,
    officialCategory: "pothole",
    priority: "medium",
    latitude: 31.95,
    longitude: 35.91,
    workStartedAt: started,
    resolvedAt: resolved,
    citizenConfirmedAt: null,
  };

  const correction = {
    reportId: rid,
    citizenId: "c1",
    reasonType: "incorrect_status",
    reason: "Complaint remains unresolved",
    status: "pending",
    createdAt: started,
    hasImage: true,
    imageFormat: "png",
    imagePublicId: `rasd/corrections/${rid}/${cid}`,
  };

  try {
    await env.clearFirestore();

    await env.withSecurityRulesDisabled(async ctx => {
      const db = ctx.firestore();

      for (const [uid, cityId, accountStatus] of [
        ["e1", "amman", "active"],
        ["e2", "irbid", "active"],
        ["e3", "amman", "suspended"],
      ]) {
        await setDoc(doc(db, "employees", uid), {
          role: "employee",
          cityId,
          accountStatus,
        });
      }

      for (const uid of ["c1", "c2"]) {
        await setDoc(doc(db, "citizens", uid), {
          role: "citizen",
          accountStatus: "active",
        });
      }

      await setDoc(doc(db, "reports", rid), base);

      await setDoc(doc(db, "reports", "pending-report"), {
        ...base,
        reportId: "pending-report",
        reviewStatus: "awaiting_review",
        status: "pending",
        workStartedAt: null,
        resolvedAt: null,
      });

      await setDoc(
        doc(db, "reports", rid, "correctionRequests", cid),
        correction
      );

      await setDoc(doc(db, "gov_citizens", "test"), {
        protected: true,
      });

      await setDoc(doc(db, "gov_employees", "test"), {
        protected: true,
      });
    });

    const clients = new Map();

    function db(uid) {
      if (!clients.has(uid)) {
        clients.set(
          uid,
          uid === "anonymous"
            ? env.unauthenticatedContext().firestore()
            : env.authenticatedContext(uid).firestore()
        );
      }

      return clients.get(uid);
    }

    const report = (uid, id = rid) =>
      doc(db(uid), "reports", id);

    const request = (uid, id = cid) =>
      doc(db(uid), "reports", rid, "correctionRequests", id);

    const audit = (uid, id = aid) =>
      doc(db(uid), "reports", rid, "auditHistory", id);

    const proposal = (uid, id = pid) =>
      doc(db(uid), "reports", rid, "locationProposals", id);

    const note = uid =>
      doc(db(uid), "reports", rid, "employeeNotes", "note1");

    await check("Citizen reads own report", () =>
      assertSucceeds(getDoc(report("c1")))
    );

    await check("Other citizen denied", () =>
      assertFails(getDoc(report("c2")))
    );

    await check("Same-city employee reads report", () =>
      assertSucceeds(getDoc(report("e1")))
    );

    for (const uid of ["e2", "e3", "anonymous"]) {
      await check(`${uid} report access denied`, () =>
        assertFails(getDoc(report(uid)))
      );
    }

    for (const [name, changes] of [
      ["Priority", { priority: "high" }],
      ["Official category", { officialCategory: "garbage" }],
      ["Resolution status", { status: "in_progress" }],
      ["Review status", { reviewStatus: "rejected" }],
      ["Official GPS", { officialLatitude: 31.96 }],
      ["Original GPS", { latitude: 31.96 }],
      ["Official area", { officialAreaId: "other" }],
      ["Original category", { category: "garbage" }],
      ["AI prediction", { aiPredictedCategory: "garbage" }],
      ["Citizen selection", { citizenSelectedCategory: "garbage" }],
      ["City reassignment", { cityId: "irbid" }],
      ["Citizen ownership", { citizenId: "c2" }],
    ]) {
      await check(`Direct employee ${name} denied`, () =>
        assertFails(updateDoc(report("e1"), changes))
      );
    }

    function auditValues(data) {
      return {
        priority: data.priority,
        officialCategory: data.officialCategory,
        status: data.status,
        workStartedAt: data.workStartedAt,
        resolvedAt: data.resolvedAt,
        citizenConfirmedAt: data.citizenConfirmedAt,
      };
    }

    await check("Atomic employee priority bypass denied", async () => {
      const batch = writeBatch(db("e1"));

      batch.update(report("e1"), {
        priority: "high",
        lastAuditId: aid,
      });

      batch.set(audit("e1"), {
        reportId: rid,
        actorUid: "e1",
        cityId: "amman",
        action: "priority_changed",
        oldValues: auditValues(base),
        newValues: {
          ...auditValues(base),
          priority: "high",
        },
        createdAt: serverTimestamp(),
      });

      await assertFails(batch.commit());
    });

    await check("Atomic initial review bypass denied", async () => {
      const batch = writeBatch(db("e1"));
      const target = report("e1", "pending-report");

      batch.update(target, {
        reviewStatus: "approved",
        reviewedBy: "e1",
        reviewedAt: serverTimestamp(),
        rejectionReason: null,
        officialCategory: "pothole",
        priority: "medium",
      });

      batch.set(doc(target, "auditHistory", "initial-review"), {
        reportId: "pending-report",
        actorUid: "e1",
        cityId: "amman",
        action: "complaint_approved",
        oldValues: {
          reviewStatus: "awaiting_review",
          officialCategory: "pothole",
          priority: "medium",
        },
        newValues: {
          reviewStatus: "approved",
          officialCategory: "pothole",
          priority: "medium",
          rejectionReason: null,
        },
        createdAt: serverTimestamp(),
      });

      await assertFails(batch.commit());
    });

    await check("Citizen direct correction submission denied", () =>
      assertFails(
        setDoc(request("c1", "D".repeat(20)), {
          reportId: rid,
          citizenId: "c1",
          reasonType: "incorrect_status",
          reason: "Incorrect resolution",
          status: "pending",
          createdAt: serverTimestamp(),
        })
      )
    );

    await check("Citizen reads own correction", () =>
      assertSucceeds(getDoc(request("c1")))
    );

    await check("Same-city employee reads correction", () =>
      assertSucceeds(getDoc(request("e1")))
    );

    for (const uid of ["c2", "e2", "e3", "anonymous"]) {
      await check(`${uid} correction read denied`, () =>
        assertFails(getDoc(request(uid)))
      );
    }

    await check("Direct correction decision denied", () =>
      assertFails(
        updateDoc(request("e1"), {
          status: "accepted",
          decidedBy: "e1",
          decidedAt: serverTimestamp(),
          decisionReason: null,
          reopened: false,
        })
      )
    );

    await check("Atomic correction reopening bypass denied", async () => {
      const batch = writeBatch(db("e1"));

      batch.update(request("e1"), {
        status: "accepted",
        decidedBy: "e1",
        decidedAt: serverTimestamp(),
        decisionReason: null,
        reopened: true,
      });

      batch.update(report("e1"), {
        status: "in_progress",
        resolvedAt: null,
        citizenConfirmedAt: null,
        lastCorrectionRequestId: cid,
      });

      batch.set(doc(request("e1"), "audit", "decision"), {
        reportId: rid,
        requestId: cid,
        actorUid: "e1",
        cityId: "amman",
        action: "correction_accepted",
        oldValues: {
          requestStatus: "pending",
          complaintStatus: "resolved",
          resolvedAt: resolved,
          citizenConfirmedAt: null,
        },
        newValues: {
          requestStatus: "accepted",
          complaintStatus: "in_progress",
          resolvedAt: null,
          citizenConfirmedAt: null,
          reopened: true,
          decisionReason: null,
        },
        createdAt: serverTimestamp(),
      });

      await assertFails(batch.commit());
    });

    await check("Evidence metadata immutable", () =>
      assertFails(
        updateDoc(request("e1"), {
          imagePublicId: "forged",
        })
      )
    );

    await check("Correction deletion denied", () =>
      assertFails(deleteDoc(request("c1")))
    );

    const proposalData = {
      reportId: rid,
      actorUid: "e1",
      cityId: "amman",
      originalLatitude: 31.95,
      originalLongitude: 35.91,
      proposedLatitude: 31.96,
      proposedLongitude: 35.92,
      reason: "Incorrect map pin",
      status: "pending_geographic_validation",
      createdAt: serverTimestamp(),
    };

    await check("Valid location proposal allowed", () =>
      assertSucceeds(setDoc(proposal("e1"), proposalData))
    );

    await check("Cross-city location proposal denied", () =>
      assertFails(
        setDoc(proposal("e2", "Q".repeat(20)), {
          ...proposalData,
          actorUid: "e2",
        })
      )
    );

    await check("Forged validation outcome denied", () =>
      assertFails(
        updateDoc(proposal("e1"), {
          validationOutcome: "validated_same_city",
        })
      )
    );

    await check("Forged validation document denied", () =>
      assertFails(
        setDoc(doc(proposal("e1"), "validation", "geographic"), {
          outcome: "validated_same_city",
          applied: false,
        })
      )
    );

    await check("Direct proposal application denied", () =>
      assertFails(
        updateDoc(proposal("e1"), {
          status: "applied",
        })
      )
    );

    await check("Cross-city proposal read denied", () =>
      assertFails(getDoc(proposal("e2")))
    );

    await check("Valid employee note allowed", () =>
      assertSucceeds(
        setDoc(note("e1"), {
          text: "Inspection completed",
          employeeId: "e1",
          createdAt: serverTimestamp(),
        })
      )
    );

    await check("Citizen internal notes denied", () =>
      assertFails(getDoc(note("c1")))
    );

    await check("Cross-city internal notes denied", () =>
      assertFails(getDoc(note("e2")))
    );

    await check("Employee note modification denied", () =>
      assertFails(updateDoc(note("e1"), { text: "Modified" }))
    );

    await check("Direct citizen confirmation denied", () =>
      assertFails(
        updateDoc(report("c1"), {
          citizenConfirmedAt: serverTimestamp(),
        })
      )
    );

    await check("Audited citizen confirmation allowed", async () => {
      const batch = writeBatch(db("c1"));

      batch.update(report("c1"), {
        citizenConfirmedAt: serverTimestamp(),
        lastAuditId: aid,
      });

      batch.set(audit("c1"), {
        reportId: rid,
        actorUid: "c1",
        cityId: "amman",
        action: "citizen_confirmed",
        oldValues: auditValues(base),
        newValues: {
          ...auditValues(base),
          citizenConfirmedAt: serverTimestamp(),
        },
        createdAt: serverTimestamp(),
      });

      await assertSucceeds(batch.commit());
    });

    await check("Employee reads confirmation audit", () =>
      assertSucceeds(getDoc(audit("e1")))
    );

    await check("Citizen internal audit read denied", () =>
      assertFails(getDoc(audit("c1")))
    );

    await check("Audit modification denied", () =>
      assertFails(updateDoc(audit("e1"), { actorUid: "forged" }))
    );

    await check("Audit deletion denied", () =>
      assertFails(deleteDoc(audit("e1")))
    );

    for (const name of ["gov_citizens", "gov_employees"]) {
      for (const uid of ["anonymous", "c1", "e1", "e2", "e3"]) {
        await check(`${uid} ${name} read denied`, () =>
          assertFails(getDoc(doc(db(uid), name, "test")))
        );

        await check(`${uid} ${name} list denied`, () =>
          assertFails(getDocs(collection(db(uid), name)))
        );

        await check(`${uid} ${name} write denied`, () =>
          assertFails(
            setDoc(doc(db(uid), name, "forged"), {
              protected: false,
            })
          )
        );
      }
    }

    await check("Original data and evidence preserved", async () => {
      await env.withSecurityRulesDisabled(async ctx => {
        const admin = ctx.firestore();

        const saved = (
          await getDoc(doc(admin, "reports", rid))
        ).data();

        const savedCorrection = (
          await getDoc(
            doc(admin, "reports", rid, "correctionRequests", cid)
          )
        ).data();

        assert.equal(saved.category, base.category);
        assert.equal(saved.priority, base.priority);
        assert.equal(saved.latitude, base.latitude);
        assert.equal(saved.longitude, base.longitude);
        assert.equal(saved.cityId, base.cityId);
        assert.equal(saved.status, "resolved");
        assert.ok(saved.citizenConfirmedAt instanceof Timestamp);
        assert.deepEqual(savedCorrection, correction);
      });
    });

    console.log(
      "\nWEEK 4 BACKEND-ONLY SECURITY PASSED: " + passed
    );
  } finally {
    await env.cleanup();
  }
}

main().catch(error => {
  console.error("SECURITY TEST FAILED:", error);
  process.exitCode = 1;
});