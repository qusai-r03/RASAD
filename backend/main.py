import asyncio
import os
from contextlib import asynccontextmanager

import firebase_admin
from firebase_admin import credentials, firestore
from fastapi import FastAPI

from backend.alerts.events import worker
from backend.alerts.routes import router as alerts_router
from backend.cors import configure_cors
from backend.auth.routes import router as auth_router
from backend.auth.session import router as session_router
from backend.reports.routes import router as reports_router
from backend.reports.shared_map import router as shared_map_router
from backend.reports.routing import router as routing_router
from backend.reports.correction_routes import router as correction_router
from backend.reports.employee_routes import router as employee_router
from backend.reports.employee_edit_routes import router as employee_edit_router
from backend.reports.correction_decision_routes import router as correction_decision_router
from backend.reports.location_validation_routes import router as location_validation_router


RASD_PROJECT_ID = "rasd-5896e"
GOV_PROJECT_ID = "rasd-government-simulation"

SERVICE_ACCOUNT_ID = (
    "firebase-adminsdk-fbsvc@rasd-5896e.iam.gserviceaccount.com"
)


def initialize_firebase():
    try:
        rasd_app = firebase_admin.get_app()
    except ValueError:
        rasd_app = firebase_admin.initialize_app(
            credentials.ApplicationDefault(),
            {
                "projectId": RASD_PROJECT_ID,
                "serviceAccountId": SERVICE_ACCOUNT_ID,
            },
        )

    try:
        government_app = firebase_admin.get_app("government")
    except ValueError:
        government_app = firebase_admin.initialize_app(
            credentials.ApplicationDefault(),
            {"projectId": GOV_PROJECT_ID},
            name="government",
        )

    return (
        firestore.client(app=rasd_app),
        firestore.client(app=government_app),
    )


@asynccontextmanager
async def lifespan(app: FastAPI):
    rasd_db, government_db = initialize_firebase()

    rasd_db.collection("citizens").limit(1).get()
    government_db.collection("gov_citizens").limit(1).get()
    government_db.collection("gov_employees").limit(1).get()

    print("RASD Firebase connected")
    print("Government Firebase connected")

    task = asyncio.create_task(worker(rasd_db))
    try:
        yield
    finally:
        task.cancel()
        await asyncio.gather(task, return_exceptions=True)


app = FastAPI(
    title="RASD Authentication API",
    version="1.0.0",
    lifespan=lifespan,
)

configure_cors(app)

app.include_router(auth_router)
app.include_router(alerts_router)
app.include_router(shared_map_router)
app.include_router(routing_router)
app.include_router(session_router)
app.include_router(reports_router)

if os.getenv("RASD_ENABLE_HOSTED_AI") == "true":
    from backend.ai.routes import router as prediction_router
    app.include_router(prediction_router)

app.include_router(correction_router)
app.include_router(employee_router)
app.include_router(employee_edit_router)
app.include_router(correction_decision_router)
app.include_router(location_validation_router)

@app.get("/health")
def health_check():
    return {"status": "ok", "service": "RASD Backend"}
