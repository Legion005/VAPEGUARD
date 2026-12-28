const productAdminForm = document.getElementById('productAdminForm');
const adminProductMessage = document.getElementById('adminProductMessage');
const productTableBody = document.getElementById('productTableBody');
const adminLogsTable = document.getElementById('adminLogsTable');
const employeeForm = document.getElementById('employeeForm');
const employeeMessage = document.getElementById('employeeMessage');
const employeeTableBody = document.getElementById('employeeTableBody');
const enrollVideo = document.getElementById('enrollVideo');
const enrollFaceOverlay = document.getElementById('enrollFaceOverlay');
const enrollFaceLockBox = document.getElementById('enrollFaceLockBox');
const enrollmentStage = enrollVideo.parentElement;
const startEnrollmentCameraBtn = document.getElementById('startEnrollmentCameraBtn');
const employeeSubmitBtn = document.getElementById('employeeSubmitBtn');

let enrollmentStream = null;
let faceModelsLoaded = false;
let enrollmentDetectionRunning = false;
let enrollmentFaceLocked = false;
let enrollmentSubmitting = false;
let enrollmentDescriptor = null;
let enrollmentStableFrames = 0;
let previousEnrollmentBox = null;

const REQUIRED_ENROLLMENT_FRAMES = 3;

function escapeHTML(value) {
  return String(value).replace(/[&<>"']/g, (character) => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#39;',
  })[character]);
}

function setEmployeeMessage(type, message) {
  employeeMessage.className = `result-box ${type}`;
  employeeMessage.textContent = message;
}

function resetEnrollmentFace() {
  enrollmentFaceLocked = false;
  enrollmentDescriptor = null;
  enrollmentStableFrames = 0;
  previousEnrollmentBox = null;
  enrollFaceLockBox.hidden = true;
  enrollFaceLockBox.dataset.state = 'searching';
  employeeSubmitBtn.disabled = true;
}

function updateEnrollmentFaceLock(detection) {
  const face = detection.detection.box;
  const stageWidth = enrollmentStage.clientWidth;
  const stageHeight = enrollmentStage.clientHeight;
  const scale = Math.max(stageWidth / enrollVideo.videoWidth, stageHeight / enrollVideo.videoHeight);
  const offsetX = (stageWidth - enrollVideo.videoWidth * scale) / 2;
  const offsetY = (stageHeight - enrollVideo.videoHeight * scale) / 2;
  const width = face.width * scale;
  const height = face.height * scale;
  const left = stageWidth - (face.x * scale + offsetX) - width;
  const top = face.y * scale + offsetY;
  const target = enrollmentStage.querySelector('.face-target');
  const insideTarget =
    left >= target.offsetLeft &&
    top >= target.offsetTop &&
    left + width <= target.offsetLeft + target.offsetWidth &&
    top + height <= target.offsetTop + target.offsetHeight;

  enrollFaceLockBox.hidden = false;
  enrollFaceLockBox.style.left = `${left}px`;
  enrollFaceLockBox.style.top = `${top}px`;
  enrollFaceLockBox.style.width = `${width}px`;
  enrollFaceLockBox.style.height = `${height}px`;

  if (!insideTarget) {
    enrollmentStableFrames = 0;
    previousEnrollmentBox = null;
    enrollmentFaceLocked = false;
    enrollmentDescriptor = null;
    enrollFaceLockBox.dataset.state = 'outside';
    employeeSubmitBtn.disabled = true;
    enrollFaceOverlay.textContent = 'Geser wajah hingga seluruh kotak masuk ke bingkai';
    return;
  }

  const centerX = left + width / 2;
  const centerY = top + height / 2;
  const isStable = previousEnrollmentBox &&
    Math.abs(centerX - previousEnrollmentBox.centerX) < stageWidth * 0.06 &&
    Math.abs(centerY - previousEnrollmentBox.centerY) < stageHeight * 0.06 &&
    Math.abs(width - previousEnrollmentBox.width) < previousEnrollmentBox.width * 0.2;

  enrollmentStableFrames = isStable ? enrollmentStableFrames + 1 : 1;
  previousEnrollmentBox = { centerX, centerY, width };
  enrollmentFaceLocked = enrollmentStableFrames >= REQUIRED_ENROLLMENT_FRAMES;
  enrollmentDescriptor = enrollmentFaceLocked ? Array.from(detection.descriptor) : null;
  enrollFaceLockBox.dataset.state = enrollmentFaceLocked ? 'locked' : 'searching';
  employeeSubmitBtn.disabled = !enrollmentFaceLocked || enrollmentSubmitting;
  enrollFaceOverlay.textContent = enrollmentFaceLocked
    ? 'Wajah terkunci — siap didaftarkan'
    : `Tahan posisi wajah untuk mengunci... ${enrollmentStableFrames}/${REQUIRED_ENROLLMENT_FRAMES}`;
}

async function monitorEnrollmentFace() {
  if (enrollmentDetectionRunning || !enrollmentStream?.active) {
    return;
  }

  enrollmentDetectionRunning = true;
  try {
    while (enrollmentStream?.active) {
      if (enrollVideo.readyState >= HTMLMediaElement.HAVE_CURRENT_DATA && enrollVideo.videoWidth > 0) {
        const detections = await faceapi
          .detectAllFaces(enrollVideo, new faceapi.TinyFaceDetectorOptions())
          .withFaceLandmarks()
          .withFaceDescriptors();

        if (detections.length === 1) {
          updateEnrollmentFaceLock(detections[0]);
        } else {
          resetEnrollmentFace();
          enrollFaceOverlay.textContent = detections.length > 1
            ? 'Pastikan hanya satu wajah terlihat'
            : 'Wajah belum terdeteksi';
        }
      }

      await new Promise((resolve) => setTimeout(resolve, 500));
    }
  } catch (error) {
    resetEnrollmentFace();
    enrollFaceOverlay.textContent = 'Pengenalan wajah gagal. Periksa koneksi lalu coba lagi.';
    setEmployeeMessage('error', error.message || 'Pengenalan wajah saat pendaftaran gagal.');
    console.error(error);
  } finally {
    enrollmentDetectionRunning = false;
  }
}

async function loadProducts() {
  const response = await fetch('/api/products');
  if (!response.ok) {
    throw new Error(`Gagal memuat produk (${response.status}).`);
  }
  const data = await response.json();

  productTableBody.innerHTML = data.products
    .map(
      (product) => `
        <tr>
          <td>${escapeHTML(product.serial)}</td>
          <td>${escapeHTML(product.name)}</td>
          <td>${escapeHTML(product.batch)}</td>
          <td>${escapeHTML(product.manufacturer)}</td>
        </tr>
      `
    )
    .join('');
}

async function loadLogs() {
  const response = await fetch('/api/admin/logs');
  if (!response.ok) {
    throw new Error(`Gagal memuat riwayat absensi (${response.status}).`);
  }
  const data = await response.json();

  adminLogsTable.innerHTML = data.logs
    .map(
      (log) => `
        <tr>
          <td>${escapeHTML(log.employee_id)}</td>
          <td>${escapeHTML(log.employee_name)}</td>
          <td>${log.action === 'check_in' ? 'Masuk' : 'Pulang'}</td>
          <td>${escapeHTML(new Date(log.created_at).toLocaleString('id-ID'))}</td>
        </tr>
      `
    )
    .join('');
}

async function loadEmployees() {
  const response = await fetch('/api/admin/employees');
  if (!response.ok) {
    throw new Error(`Gagal memuat data karyawan (${response.status}).`);
  }
  const data = await response.json();

  employeeTableBody.innerHTML = data.employees
    .map(
      (employee) => `
        <tr>
          <td>${escapeHTML(employee.employee_id)}</td>
          <td>${escapeHTML(employee.employee_name)}</td>
        </tr>
      `
    )
    .join('');
}

async function loadFaceModels() {
  if (faceModelsLoaded) {
    return;
  }
  if (typeof faceapi === 'undefined') {
    throw new Error('Library pengenalan wajah tidak tersedia. Periksa koneksi internet.');
  }

  const modelUrl = 'https://cdn.jsdelivr.net/gh/vladmandic/face-api@1.7.12/model';
  await Promise.all([
    faceapi.nets.tinyFaceDetector.loadFromUri(modelUrl),
    faceapi.nets.faceLandmark68Net.loadFromUri(modelUrl),
    faceapi.nets.faceRecognitionNet.loadFromUri(modelUrl),
  ]);
  faceModelsLoaded = true;
}

async function startEnrollmentCamera() {
  if (enrollmentStream?.active) {
    return;
  }
  if (!window.isSecureContext || !navigator.mediaDevices?.getUserMedia) {
    setEmployeeMessage('error', 'Kamera pendaftaran hanya tersedia melalui HTTPS atau localhost.');
    return;
  }

  startEnrollmentCameraBtn.disabled = true;
  startEnrollmentCameraBtn.textContent = 'Menghubungkan...';
  try {
    resetEnrollmentFace();
    enrollmentStream = await navigator.mediaDevices.getUserMedia({
      video: { facingMode: { ideal: 'user' } },
      audio: false,
    });
    enrollVideo.srcObject = enrollmentStream;
    await enrollVideo.play();
    await loadFaceModels();
    enrollFaceOverlay.textContent = 'Posisikan satu wajah di dalam bingkai.';
    setEmployeeMessage('neutral', 'Tahan posisi wajah hingga kotak berubah hijau dan terkunci.');
    void monitorEnrollmentFace();
  } catch (error) {
    enrollmentStream?.getTracks().forEach((track) => track.stop());
    enrollmentStream = null;
    enrollVideo.srcObject = null;
    enrollFaceOverlay.textContent = 'Kamera atau model wajah tidak tersedia';
    setEmployeeMessage('error', error.message || 'Kamera pendaftaran gagal dibuka.');
    console.error(error);
  } finally {
    startEnrollmentCameraBtn.disabled = false;
    startEnrollmentCameraBtn.textContent = 'Buka Kamera Pendaftaran';
  }
}

employeeForm.addEventListener('submit', async (event) => {
  event.preventDefault();
  if (!enrollmentStream?.active || !enrollmentFaceLocked || !enrollmentDescriptor) {
    setEmployeeMessage('error', 'Wajah harus berada di dalam bingkai dan terkunci sebelum didaftarkan.');
    return;
  }

  enrollmentSubmitting = true;
  employeeSubmitBtn.disabled = true;
  try {
    const response = await fetch('/api/admin/employees', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        employee_id: document.getElementById('employeeId').value.trim(),
        employee_name: document.getElementById('employeeName').value.trim(),
        face_descriptor: enrollmentDescriptor,
      }),
    });
    const data = await response.json();
    setEmployeeMessage(data.success ? 'success' : 'error', data.message);

    if (data.success) {
      employeeForm.reset();
      await loadEmployees();
    }
  } catch (error) {
    console.error(error);
    setEmployeeMessage('error', error.message || 'Gagal mendaftarkan wajah karyawan.');
  } finally {
    enrollmentSubmitting = false;
    employeeSubmitBtn.disabled = !enrollmentFaceLocked;
  }
});

productAdminForm.addEventListener('submit', async (event) => {
  event.preventDefault();

  const payload = {
    serial: document.getElementById('adminSerial').value,
    name: document.getElementById('adminName').value,
    batch: document.getElementById('adminBatch').value,
    manufacturer: document.getElementById('adminManufacturer').value,
  };

  try {
    const response = await fetch('/api/admin/products', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(payload),
    });
    const data = await response.json();
    adminProductMessage.className = data.success ? 'result-box success' : 'result-box error';
    adminProductMessage.textContent = data.message;

    if (data.success) {
      productAdminForm.reset();
      await loadProducts();
    }
  } catch (error) {
    console.error(error);
    adminProductMessage.className = 'result-box error';
    adminProductMessage.textContent = 'Gagal menyimpan produk. Periksa koneksi lalu coba lagi.';
  }
});

startEnrollmentCameraBtn.addEventListener('click', startEnrollmentCamera);
window.addEventListener('beforeunload', () => {
  enrollmentStream?.getTracks().forEach((track) => track.stop());
});

loadProducts().catch((error) => console.error(error));
loadLogs().catch((error) => console.error(error));
loadEmployees().catch((error) => console.error(error));
setInterval(() => loadLogs().catch((error) => console.error(error)), 5000);
