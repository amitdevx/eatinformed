# EatInformed Backend API Contract Specification

## Overview
This document specifies the exact contract between the EatInformed mobile application (`main/`) and the Next.js backend (`src/app/api/`).

In the current release candidate, backend live connection is intentionally deferred in the mobile app. All user-facing views truthfully display:
> *"Preview only · analysis is not connected"*
> *"Product analysis and account history are not connected in this preview. Sample results are not saved as scans."*

---

## 1. Authentication & Identity
- **Endpoint:** `/api/auth/[...action]`
- **Header:** `Authorization: Bearer <firebase_id_token>`
- **Guest / Anonymous:** Firebase Anonymous Auth supported (`identity.uid` scoped Firestore collection).
- **Session Management:** Secure token storage in platform keystore (Keychain / EncryptedSharedPreferences).

---

## 2. Scan Analysis (`POST /api/scan`)

### Request
- **Method:** `POST`
- **Headers:**
  - `Content-Type: application/json`
  - `Idempotency-Key: <string>` (regex: `^[a-zA-Z0-9_-]{16,128}$`)
- **Body:**
  ```json
  {
    "image": "data:image/jpeg;base64,..."
  }
  ```
- **Image Constraints:** Valid JPEG, PNG, or WebP; normalized payload; max 10MB.

### Success Response (200 OK)
```json
{
  "status": "success",
  "schemaVersion": 1,
  "scanId": "scan_uuid",
  "requestId": "req_uuid",
  "productName": "Oat Milk Barista Edition",
  "brand": "Oatly",
  "ingredients": ["Water", "Oats", "Rapeseed oil", "Dipotassium phosphate"],
  "novaGroup": 3,
  "additives": [
    {
      "code": "E340",
      "name": "Dipotassium phosphate",
      "riskLevel": "moderate",
      "description": "Acidity regulator"
    }
  ],
  "allergens": ["Gluten"],
  "warnings": [],
  "cleanScore": 82
}
```

### Idempotent Replay
- When re-submitting with identical `Idempotency-Key` and hash:
  Returns cached response with `"idempotentReplay": true`.

### Error Responses
- `400 invalid_input`: Missing or invalid image field.
- `400 invalid_idempotency_key`: Missing or malformed key.
- `422 label_unreadable`: Unreadable label photo or no food ingredients detected.
- `429 quota_limit_reached`: Scan quota exhausted. Includes `Retry-After` header and `retryAfterSeconds`.
- `502 invalid_ai_output`: Analysis service returned invalid structure.
- `503 ai_offline`: Food analysis service temporarily unavailable.

---

## 3. History Management (`/api/history`)

### Retrieve Scan History (`GET /api/history`)
- **Parameters:**
  - `cursor` (optional): SHA-256 ID of previous page's last item (regex: `^[a-f0-9]{64}$`).
- **Response (200 OK):**
  ```json
  {
    "items": [...],
    "totalScans": 14,
    "nextCursor": "abc123..."
  }
  ```

### Delete Scan Record (`DELETE /api/history?id=<scan_id>`)
- **Parameters:**
  - `id`: Exact scan identifier (regex: `^[a-f0-9]{64}$`).
- **Response:**
  ```json
  {
    "status": "success"
  }
  ```

---

## 4. Quota Inspection (`GET /api/scan?quota=true`)
- **Response:**
  ```json
  {
    "status": "success",
    "quota": {
      "remaining": 15,
      "limit": 20,
      "resetTime": "2026-11-29T00:00:00Z"
    },
    "requestId": "req_uuid"
  }
  ```

---

## 5. Mobile App State Mapping
- Disconnected / Preview mode: Displays truthful indicators in `ScannerSheet`, `HomeScreen`, `ScanHistoryScreen`, and `ProfileScreen`.
- No sample data is sent to `/api/history` or persisted into user scan totals.
- Gate Requirement: "Connected" badge or cloud sync shall only be enabled once an active staging environment verifies full end-to-end token refresh and image upload.
