const productForm = document.getElementById('productForm');
const serialInput = document.getElementById('serialInput');
const productResult = document.getElementById('productResult');
const productStatusLight = document.getElementById('productStatusLight');

const video = document.getElementById('video');
const startCameraBtn = document.getElementById('startCameraBtn');
const cameraStatus = document.getElementById('cameraStatus');
const attendanceResult = document.getElementById('attendanceResult');
const faceOverlay = document.getElementById('faceOverlay');
const faceLockBox = document.getElementById('faceLockBox');
const cameraStage = video.parentElement;

let stream = null;
let modelsLoaded = false;
let detectionRunning = false;
let faceDetected = false;
let attendanceSubmitting = false;
let attendanceCycleSubmitted = false;
let attendanceAbsenceFrames = 0;
let latestFaceDescriptor = null;
let stableFaceFrames = 0;
let previousFaceBox = null;

const REQUIRED_STABLE_FACE_FRAMES = 3;
const REQUIRED_ABSENCE_FRAMES = 3;

function setProductResult(type, message) {
  productResult.className = `result-box ${type}`;
  productResult.textContent = message;
}

function setAttendanceResult(type, message) {
  attendanceResult.className = `result-box ${type}`;
  attendanceResult.textContent = message;
}

function updateFaceLock(detection) {
  const face = detection.detection.box;
  const stageWidth = cameraStage.clientWidth;
  const stageHeight = cameraStage.clientHeight;
  const scale = Math.max(stageWidth / video.videoWidth, stageHeight / video.videoHeight);
  const offsetX = (stageWidth - video.videoWidth * scale) / 2;
  const offsetY = (stageHeight - video.videoHeight * scale) / 2;
  const width = face.width * scale;
  const height = face.height * scale;
  const left = stageWidth - (face.x * scale + offsetX) - width;
  const top = face.y * scale + offsetY;
  const target = cameraStage.querySelector('.face-target');
  const insideTarget =
    left >= target.offsetLeft &&
    top >= target.offsetTop &&
    left + width <= target.offsetLeft + target.offsetWidth &&
    top + height <= target.offsetTop + target.offsetHeight;

  faceLockBox.hidden = false;
  faceLockBox.style.left = `${left}px`;
  faceLockBox.style.top = `${top}px`;
  faceLockBox.style.width = `${width}px`;
  faceLockBox.style.height = `${height}px`;

  if (!insideTarget) {
    stableFaceFrames = 0;
    previousFaceBox = null;
    attendanceAbsenceFrames += 1;
    faceLockBox.dataset.state = 'outside';
    faceDetected = false;
    latestFaceDescriptor = null;
    if (attendanceAbsenceFrames >= REQUIRED_ABSENCE_FRAMES) {
      attendanceCycleSubmitted = false;
    }
    faceOverlay.textContent = 'Geser wajah hingga seluruh kotak masuk ke bingkai';
    return false;
  }

  attendanceAbsenceFrames = 0;
  const centerX = left + width / 2;
  const centerY = top + height / 2;
  const isStable = previousFaceBox &&
    Math.abs(centerX - previousFaceBox.centerX) < stageWidth * 0.06 &&
    Math.abs(centerY - previousFaceBox.centerY) < stageHeight * 0.06 &&
    Math.abs(width - previousFaceBox.width) < previousFaceBox.width * 0.2;

  stableFaceFrames = isStable ? stableFaceFrames + 1 : 1;
  previousFaceBox = { centerX, centerY, width };

  const locked = stableFaceFrames >= REQUIRED_STABLE_FACE_FRAMES;
  faceLockBox.dataset.state = locked ? 'locked' : 'searching';
  faceDetected = locked;
  latestFaceDescriptor = locked ? Array.from(detection.descriptor) : null;
  faceOverlay.textContent = locked
    ? 'Wajah terkunci — absensi otomatis diproses'
    : `Tahan posisi wajah untuk mengunci... ${stableFaceFrames}/${REQUIRED_STABLE_FACE_FRAMES}`;
  return locked;
}

function resetFaceLock() {
  stableFaceFrames = 0;
  previousFaceBox = null;
  faceDetected = false;
  latestFaceDescriptor = null;
  attendanceAbsenceFrames += 1;
  if (attendanceAbsenceFrames >= REQUIRED_ABSENCE_FRAMES) {
    attendanceCycleSubmitted = false;
  }
  faceLockBox.hidden = true;
  faceLockBox.dataset.state = 'searching';
}

productForm.addEventListener('submit', async (event) => {
  event.preventDefault();

  const serial = serialInput.value.trim();
  if (!serial) {
    setProductResult('error', 'Nomor seri tidak boleh kosong.');
    productStatusLight.style.background = '#f87171';
    return;
  }

  try {
    const response = await fetch('/api/verify-product', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ serial }),
    });

    const data = await response.json();

    if (data.valid) {
      const details = data.product;
      setProductResult(
        'success',
        `${data.message} Produk ${details.name} dengan batch ${details.batch} dan produsen ${details.manufacturer} telah terverifikasi.`
      );
      productStatusLight.style.background = '#34d399';
      productStatusLight.style.boxShadow = '0 0 18px rgba(52, 211, 153, 0.9)';
    } else {
      setProductResult('error', data.message);
      productStatusLight.style.background = '#f87171';
      productStatusLight.style.boxShadow = '0 0 18px rgba(248, 113, 113, 0.8)';
    }
  } catch (error) {
    setProductResult('error', 'Gagal memeriksa produk. Silakan coba lagi.');
    productStatusLight.style.background = '#f87171';
    productStatusLight.style.boxShadow = '0 0 18px rgba(248, 113, 113, 0.8)';
  }
});

async function loadModels() {
  if (modelsLoaded) {
    return;
  }

  const MODEL_URL = 'https://cdn.jsdelivr.net/gh/vladmandic/face-api@1.7.12/model';

  await Promise.all([
    faceapi.nets.tinyFaceDetector.loadFromUri(MODEL_URL),
    faceapi.nets.faceLandmark68Net.loadFromUri(MODEL_URL),
    faceapi.nets.faceRecognitionNet.loadFromUri(MODEL_URL),
  ]);

  modelsLoaded = true;
}

async function startCamera() {
  if (stream?.active) {
    if (!detectionRunning) {
      void startAutomaticFaceDetection();
    }
    return;
  }

  if (!window.isSecureContext) {
    cameraStatus.textContent = 'Kamera hanya dapat digunakan melalui HTTPS atau localhost.';
    return;
  }

  if (!navigator.mediaDevices?.getUserMedia) {
    cameraStatus.textContent = 'Browser ini tidak mendukung akses kamera.';
    return;
  }

  try {
    const permission = await navigator.permissions?.query({ name: 'camera' });
    if (permission?.state === 'denied') {
      cameraStatus.textContent = 'Izin kamera untuk situs ini ditolak. Buka pengaturan situs di browser, ubah Kamera menjadi Izinkan, lalu muat ulang halaman.';
      return;
    }
  } catch (error) {
    console.info('Status izin kamera tidak dapat diperiksa; tetap mencoba membuka kamera.', error);
  }

  let cameraStream;
  let requestTimedOut = false;
  startCameraBtn.disabled = true;
  startCameraBtn.textContent = 'Menghubungkan...';
  cameraStatus.textContent = 'Menunggu izin kamera dari browser...';

  try {
    const cameraRequest = navigator.mediaDevices.getUserMedia({
      video: { facingMode: { ideal: 'user' } },
      audio: false,
    });
    let timeoutId;
    cameraStream = await Promise.race([
      cameraRequest.then((result) => {
        if (requestTimedOut) {
          result.getTracks().forEach((track) => track.stop());
        }
        return result;
      }),
      new Promise((resolve, reject) => {
        timeoutId = setTimeout(() => {
          requestTimedOut = true;
          reject(new Error('camera-request-timeout'));
        }, 15000);
      }),
    ]).finally(() => clearTimeout(timeoutId));

    if (!cameraStream.getVideoTracks().some((track) => track.readyState === 'live')) {
      throw new Error('Kamera tidak mengirimkan track video yang aktif.');
    }

    video.srcObject = cameraStream;
    await video.play();

    if (video.readyState < HTMLMediaElement.HAVE_CURRENT_DATA || video.videoWidth === 0) {
      await new Promise((resolve, reject) => {
        const timeout = setTimeout(() => {
          video.removeEventListener('loadeddata', onLoadedData);
          reject(new Error('Kamera terhubung tetapi tidak mengirimkan gambar.'));
        }, 10000);

        const onLoadedData = () => {
          if (video.videoWidth > 0) {
            clearTimeout(timeout);
            video.removeEventListener('loadeddata', onLoadedData);
            resolve();
          }
        };

        video.addEventListener('loadeddata', onLoadedData);
      });
    }

    stream = cameraStream;
    attendanceCycleSubmitted = false;
    attendanceAbsenceFrames = 0;
    resetFaceLock();
    cameraStream.getVideoTracks().forEach((track) => {
      track.addEventListener('ended', () => {
        if (stream !== cameraStream) {
          return;
        }

        stream = null;
        video.srcObject = null;
        attendanceCycleSubmitted = false;
        attendanceAbsenceFrames = REQUIRED_ABSENCE_FRAMES;
        resetFaceLock();
        startCameraBtn.textContent = 'Buka Kamera';
        cameraStatus.textContent = 'Kamera terputus. Tekan Buka Kamera untuk mencoba lagi.';
        faceOverlay.textContent = 'Kamera terputus';
      }, { once: true });
    });
    cameraStatus.textContent = 'Kamera aktif dan siap mendeteksi wajah.';
    startCameraBtn.textContent = 'Kamera Aktif';
    faceOverlay.textContent = 'Memuat model pengenalan wajah...';
    void startAutomaticFaceDetection();
  } catch (error) {
    cameraStream?.getTracks().forEach((track) => track.stop());
    stream = null;
    video.srcObject = null;
    startCameraBtn.textContent = 'Buka Kamera';

    if (error.name === 'NotAllowedError' || error.name === 'SecurityError') {
      cameraStatus.textContent = 'Izin kamera ditolak. Izinkan akses kamera di pengaturan browser lalu coba lagi.';
    } else if (error.name === 'NotFoundError') {
      cameraStatus.textContent = 'Kamera tidak ditemukan pada perangkat ini.';
    } else if (error.name === 'NotReadableError') {
      cameraStatus.textContent = 'Kamera sedang digunakan aplikasi lain. Tutup aplikasi tersebut lalu coba lagi.';
    } else if (error.message === 'camera-request-timeout') {
      cameraStatus.textContent = 'Permintaan kamera belum dijawab. Izinkan kamera pada dialog browser; jika dialog tidak muncul, buka pengaturan situs dan ubah Kamera menjadi Izinkan.';
    } else if (error.message.includes('tidak mengirimkan')) {
      cameraStatus.textContent = 'Kamera terhubung tetapi gambar tidak masuk. Coba izinkan kamera untuk situs ini atau tutup aplikasi lain yang memakai kamera.';
    } else {
      cameraStatus.textContent = 'Kamera tidak dapat diakses. Periksa izin dan koneksi kamera, lalu coba lagi.';
    }
    console.error(error);
  } finally {
    startCameraBtn.disabled = false;
  }
}

async function recordAttendance() {
  if (!stream?.active || !faceDetected || !latestFaceDescriptor) {
    setAttendanceResult('error', 'Pastikan kamera aktif dan hanya satu wajah terlihat.');
    return;
  }

  attendanceSubmitting = true;
  setAttendanceResult('neutral', 'Wajah terkunci. Mencocokkan identitas dan mencatat absensi...');

  try {
    const response = await fetch('/api/attendance', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        action: 'auto',
        face_descriptor: latestFaceDescriptor,
      }),
    });

    const data = await response.json();
    setAttendanceResult(data.success ? 'success' : 'error', data.message);
    if (data.success) {
      const actionLabel = data.action === 'check_in' ? 'Absensi masuk' : 'Absensi pulang';
      faceOverlay.textContent = `${actionLabel} tercatat: ${data.employee.employee_name}`;
      cameraStatus.textContent = `ID karyawan: ${data.employee.employee_id} · ${actionLabel}`;
    }
  } catch (error) {
    console.error(error);
    setAttendanceResult('error', 'Absensi gagal dikirim. Periksa koneksi lalu coba lagi.');
  } finally {
    attendanceSubmitting = false;
  }
}

async function startAutomaticFaceDetection() {
  if (detectionRunning || !stream?.active) {
    return;
  }

  detectionRunning = true;
  cameraStatus.textContent = 'Memuat model pengenalan wajah. Pertama kali mungkin perlu beberapa saat.';

  try {
    await loadModels();
    cameraStatus.textContent = 'Kamera aktif. Posisikan wajah di tengah kamera.';

    while (stream?.active) {
      if (video.readyState >= HTMLMediaElement.HAVE_CURRENT_DATA && video.videoWidth > 0) {
        const detections = await faceapi
          .detectAllFaces(video, new faceapi.TinyFaceDetectorOptions())
          .withFaceLandmarks()
          .withFaceDescriptors();

        if (detections.length === 1) {
          const locked = updateFaceLock(detections[0]);
          if (locked && !attendanceCycleSubmitted && !attendanceSubmitting) {
            attendanceCycleSubmitted = true;
            void recordAttendance();
          } else if (!locked) {
            setAttendanceResult('neutral', 'Posisikan wajah di dalam bingkai dan tahan sebentar hingga terkunci.');
          }
        } else if (detections.length > 1) {
          resetFaceLock();
          faceOverlay.textContent = 'Pastikan hanya satu wajah terlihat';
          setAttendanceResult('neutral', 'Satu orang saja yang boleh berada di depan kamera saat absensi.');
        } else {
          resetFaceLock();
          faceOverlay.textContent = 'Wajah belum terdeteksi';
          if (!attendanceResult.classList.contains('success')) {
            setAttendanceResult('neutral', 'Posisikan wajah di tengah kamera dengan pencahayaan yang cukup.');
          }
        }
      }

      await new Promise((resolve) => setTimeout(resolve, 750));
    }
  } catch (error) {
    if (error instanceof ReferenceError || error instanceof TypeError && typeof faceapi === 'undefined') {
      setAttendanceResult('error', 'Library pengenalan wajah gagal dimuat. Muat ulang halaman dan periksa koneksi internet.');
      cameraStatus.textContent = 'Library pengenalan wajah tidak tersedia.';
      faceOverlay.textContent = 'Library pengenalan wajah tidak tersedia';
    } else {
      setAttendanceResult('error', 'Model pengenalan wajah gagal dimuat atau proses deteksi mengalami gangguan. Periksa koneksi internet lalu coba lagi.');
      cameraStatus.textContent = 'Pengenalan wajah gagal. Periksa koneksi internet dan coba lagi.';
      faceOverlay.textContent = 'Pengenalan gagal. Periksa koneksi internet.';
    }
    console.error(error);
  } finally {
    detectionRunning = false;
  }
}

startCameraBtn.addEventListener('click', startCamera);
