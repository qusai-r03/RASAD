const fs = require("node:fs");
const path = require("node:path");

const {
  initializeTestEnvironment,
  assertFails
} = require("@firebase/rules-unit-testing");

const {
  doc,
  collection,
  setDoc,
  getDocFromServer,
  getDocsFromServer,
  updateDoc,
  deleteDoc,
  query,
  where,
  writeBatch,
  setLogLevel
} = require("firebase/firestore");

setLogLevel("silent");

const host = process.env.FIRESTORE_EMULATOR_HOST || "";

const address = /^127\.0\.0\.1:(\d{1,5})$/.exec(host);

if (!address || Number(address[1]) < 1 || Number(address[1]) > 65535) {
  throw new Error("Firestore emulator isolation failed.");
}

const projectId = "demo-rasd-government";

async function testRules(label, filename) {
  const rules = fs.readFileSync(
    filename,
    "utf8"
  ).replace(/^\uFEFF/, "");

  if (!rules.trim()) {
    throw new Error("Empty government rules file.");
  }

  const env = await initializeTestEnvironment({
    projectId,
    firestore: {
      host: "127.0.0.1",
      port: Number(address[1]),
      rules
    }
  });

  let passed = 0;
  let failed = 0;

  async function denied(name, operation) {
    try {
      await assertFails(operation());
      passed++;
      console.log("PASS | " + name);
    } catch (error) {
      failed++;
      console.log("FAIL | " + name);

      if (error.code) {
        console.log("Error code: " + error.code);
      }
    }
  }

  console.log("\n======================================");
  console.log(label);
  console.log("======================================");

  try {
    await env.clearFirestore();

    const collections = [
      "gov_citizens",
      "gov_employees"
    ];

    await env.withSecurityRulesDisabled(async context => {
      const database = context.firestore();

      for (const name of collections) {
        await setDoc(
          doc(database, name, "fictional-record"),
          {
            nationalId: "0000000000",
            firstName: "Synthetic",
            lastName: "Record",
            dateOfBirth: "2000-01-01",
            testFixture: true
          }
        );

        await setDoc(
          doc(
            database,
            name,
            "fictional-record",
            "private",
            "details"
          ),
          {
            testFixture: true
          }
        );
      }

      await setDoc(
        doc(database, "future_collection", "fixture"),
        {
          testFixture: true
        }
      );
    });

    const identities = [
      {
        name: "Unauthenticated",
        context: env.unauthenticatedContext()
      },
      {
        name: "Citizen",
        context: env.authenticatedContext(
          "citizen-test",
          {role: "citizen"}
        )
      },
      {
        name: "Employee",
        context: env.authenticatedContext(
          "employee-test",
          {
            role: "employee",
            cityId: "amman"
          }
        )
      },
      {
        name: "Admin-claim client",
        context: env.authenticatedContext(
          "admin-test",
          {
            role: "admin",
            admin: true
          }
        )
      }
    ];

    for (const identity of identities) {
      const database = identity.context.firestore();

      for (const name of collections) {
        const prefix = identity.name + " | " + name;

        const existing = doc(
          database,
          name,
          "fictional-record"
        );

        const newRecord = doc(
          database,
          name,
          "new-" + identity.name.replace(/\W/g, "")
        );

        const nested = doc(
          database,
          name,
          "fictional-record",
          "private",
          "details"
        );

        await denied(
          prefix + " | direct read denied",
          () => getDocFromServer(existing)
        );

        await denied(
          prefix + " | collection listing denied",
          () => getDocsFromServer(
            collection(database, name)
          )
        );

        await denied(
          prefix + " | national ID query denied",
          () => getDocsFromServer(
            query(
              collection(database, name),
              where("nationalId", "==", "0000000000")
            )
          )
        );

        await denied(
          prefix + " | creation denied",
          () => setDoc(newRecord, {
            testFixture: true
          })
        );

        await denied(
          prefix + " | modification denied",
          () => updateDoc(existing, {
            firstName: "Modified"
          })
        );

        await denied(
          prefix + " | deletion denied",
          () => deleteDoc(existing)
        );

        await denied(
          prefix + " | nested read denied",
          () => getDocFromServer(nested)
        );

        await denied(
          prefix + " | nested write denied",
          () => setDoc(nested, {
            testFixture: "modified"
          })
        );
      }

      await denied(
        identity.name + " | unknown collection read denied",
        () => getDocFromServer(
          doc(database, "future_collection", "fixture")
        )
      );

      await denied(
        identity.name + " | unknown collection creation denied",
        () => setDoc(
          doc(database, "future_collection", "new-fixture"),
          {testFixture: true}
        )
      );

      await denied(
        identity.name + " | batch modification denied",
        () => {
          const batch = writeBatch(database);

          batch.update(
            doc(database, "gov_citizens", "fictional-record"),
            {firstName: "Modified"}
          );

          batch.update(
            doc(database, "gov_employees", "fictional-record"),
            {firstName: "Modified"}
          );

          return batch.commit();
        }
      );
    }

    console.log("\n===== " + label + " RESULTS =====");
    console.log("Passed:", passed);
    console.log("Failed:", failed);
    console.log("Total:", passed + failed);

    return {label, passed, failed};

  } finally {
    await env.clearFirestore();
    await env.cleanup();
  }
}

async function main() {
  const candidate = path.resolve(
    __dirname,
    "../../firestore.government.rules"
  );

  const deployed = process.env.RASD_GOV_DEPLOYED_RULES;

  const results = [];

  if (deployed && fs.existsSync(deployed)) {
    try {
      results.push(
        await testRules(
          "CURRENT DEPLOYED RULES - EMULATOR COPY",
          deployed
        )
      );
    } catch (error) {
      console.log("DEPLOYED RULES TEST ERROR");

      if (error.code) {
        console.log("Error code:", error.code);
      }

      results.push({
        label: "Deployed rules",
        passed: 0,
        failed: 1
      });
    }
  } else {
    console.log("UNVERIFIED | Deployed rules unavailable");

    results.push({
      label: "Deployed rules unavailable",
      passed: 0,
      failed: 1
    });
  }

  results.push(
    await testRules(
      "NEW GOVERNMENT SECURITY RULES",
      candidate
    )
  );

  console.log("\n===== GOVERNMENT SECURITY SUMMARY =====");

  for (const result of results) {
    console.log(
      result.label +
      " | Passed: " + result.passed +
      " | Failed: " + result.failed
    );
  }

  if (
    results.some(
      result => result.failed !== 0 || result.passed !== 76
    )
  ) {
    process.exitCode = 1;
    console.log("GOVERNMENT RULES REQUIRE REVIEW");
    return;
  }

  console.log("ALL 152 GOVERNMENT RULES CHECKS PASSED");
}

main().catch(error => {
  console.error("Government integration test failed.");

  if (error.code) {
    console.error("Error code:", error.code);
  }

  process.exitCode = 1;
});
