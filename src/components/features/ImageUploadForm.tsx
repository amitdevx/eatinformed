'use client';

import { useState, useRef, useEffect, useCallback, type ChangeEvent, type DragEvent } from 'react';
import { useSearchParams } from 'next/navigation';
import { useToast } from '@/hooks/use-toast';
import { useAuth } from '@/context/AuthContext';
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { AuthForm } from '@/components/features/AuthForm';
import { type ProductAnalysisOutput } from '@/ai/flows/product-analysis-types';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { Label } from '@/components/ui/label';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { Alert, AlertDescription, AlertTitle } from '@/components/ui/alert';
import { Loader2, UploadCloud, Camera, RefreshCw, AlertCircle, ScanLine, History, Trash2, Sparkles } from 'lucide-react';
import ResultsDisplay from '@/components/features/ResultsDisplay';
import { SAMPLE_PRODUCTS, type SampleProduct } from '@/lib/sample-products';
import { cn } from '@/lib/utils';
import { scanRetryPolicy } from '@/lib/scan-retry-policy';
import { quotaMessage } from '@/lib/quota-message';
import Image from 'next/image';
import { motion, AnimatePresence } from 'framer-motion';

// ponytail: lightweight client-side scan history item (zero backend DB bloat)
interface HistoryItem {
  id: string;
  timestamp: number;
  productName: string;
  brand: string;
  rating: number | null;
  novaGroup?: number | null;
  data: ProductAnalysisOutput;
  imagePreviewUrl?: string | null;
}

export function CheckPageClient() {
  const { toast } = useToast();
  const searchParams = useSearchParams();
  const { user } = useAuth();

  const [imagePreviewUrl, setImagePreviewUrl] = useState<string | null>(null);
  const [aiUploadConsent, setAiUploadConsent] = useState(false);
  const [isLoading, setIsLoading] = useState(false);
  const [elapsedSeconds, setElapsedSeconds] = useState(0);
  const [error, setError] = useState<string | null>(null);
  const [analysis, setAnalysis] = useState<{ data: ProductAnalysisOutput; ownerUid: string | null } | null>(null);
  const analysisData = analysis && (analysis.ownerUid === null || analysis.ownerUid === user?.uid)
    ? analysis.data
    : null;
  const setAnalysisData = useCallback((data: ProductAnalysisOutput | null, ownerUid: string | null = null) => {
    setAnalysis(data ? { data, ownerUid } : null);
  }, []);

  const [hasCameraPermission, setHasCameraPermission] = useState<boolean | null>(null);
  const [isDragging, setIsDragging] = useState(false);
  const [recentScans, setRecentScans] = useState<HistoryItem[]>([]);
  const [historyLoading, setHistoryLoading] = useState(false);
  const [historyError, setHistoryError] = useState<string | null>(null);
  const [historyCursor, setHistoryCursor] = useState<string | null>(null);
  const [historyLoadingMore, setHistoryLoadingMore] = useState(false);
  const [historyReloadToken, setHistoryReloadToken] = useState(0);
  const [clearingHistory, setClearingHistory] = useState(false);
  const [confirmClearAll, setConfirmClearAll] = useState(false);
  const [deletingScanIds, setDeletingScanIds] = useState<string[]>([]);
  const [pendingDeleteScan, setPendingDeleteScan] = useState<HistoryItem | null>(null);
  const [historySearch, setHistorySearch] = useState('');
  const activeHistoryUid = useRef<string | null>(user?.uid ?? null);
  activeHistoryUid.current = user?.uid ?? null;
  const prevUidRef = useRef<string | null>(user?.uid ?? null);
  const activeScanController = useRef<AbortController | null>(null);
  const enrichController = useRef<AbortController | null>(null);
  const historyGeneration = useRef(0);
  const historyController = useRef<AbortController | null>(null);
  const loadMoreGeneration = useRef(0);
  const loadMoreController = useRef<AbortController | null>(null);
  const detailGeneration = useRef(0);
  const detailController = useRef<AbortController | null>(null);
  const scanGeneration = useRef(0);
  const pendingScanAfterAuth = useRef<string | null>(null);
  const awaitAuthForPendingScan = useRef(false);
  const [authResumeTick, setAuthResumeTick] = useState(0);
  const [openAuthModal, setOpenAuthModal] = useState(false);
  const scanKey = useRef<{ uid: string; image: string; key: string } | null>(null);
  const enrichKey = useRef<{ uid: string; scanId: string; panelType: string; image: string; key: string } | null>(null);
  const fileReadGeneration = useRef(0);
  const enrichInputRef = useRef<HTMLInputElement>(null);
  const pendingEnrichType = useRef<'nutrition' | 'ingredients' | null>(null);
  const [selectedScanId, setSelectedScanId] = useState<string | null>(null);

  // Automatically load sample product if requested via query param
  useEffect(() => {
    const sampleParam = searchParams.get('sample');
    if (sampleParam) {
      const found = SAMPLE_PRODUCTS.find((p) => p.id === sampleParam);
      if (found) {
        detailController.current?.abort();
        detailGeneration.current++;
        setSelectedScanId(null);
        setAnalysisData(found.data);
        setImagePreviewUrl(null);
        setError(null);
      }
    }
  }, [searchParams, setAnalysisData]);

  const videoRef = useRef<HTMLVideoElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const streamRef = useRef<MediaStream | null>(null);
  const cameraRequestGeneration = useRef(0);

  const activeTabRef = useRef('upload');

  useEffect(() => {
    const generation = ++historyGeneration.current;
    historyController.current?.abort();
    loadMoreController.current?.abort();
    loadMoreGeneration.current++;
    detailController.current?.abort();
    detailGeneration.current++;
    const controller = new AbortController();
    historyController.current = controller;
    let active = true;
    setRecentScans([]);
    setHistoryCursor(null);
    setHistoryError(null);
    setHistoryLoadingMore(false);
    setHistoryLoading(Boolean(user));
    if (!searchParams.get('sample')) {
      setAnalysisData(null);
    }
    if (user) {
      const ownerUid = user.uid;
      user.getIdToken().then(token => fetch('/api/history?view=summary&limit=25', {
        headers: { Authorization: `Bearer ${token}` },
        signal: controller.signal,
      }))
        .then(async response => {
          if (!response.ok) throw new Error('Could not load scan history. Retry when connected.');
          return response.json();
        })
        .then(data => {
          if (active && generation === historyGeneration.current && activeHistoryUid.current === ownerUid) {
            setRecentScans(current => {
              const incoming = Array.isArray(data.items) ? (data.items as HistoryItem[]) : [];
              const incomingIds = new Set(incoming.map(item => item.id));
              const newlyAdded = current.filter(item => !incomingIds.has(item.id));
              return [...newlyAdded, ...incoming];
            });
            setHistoryCursor(data.nextCursor);
          }
        })
        .catch((error: unknown) => {
          if (controller.signal.aborted) return;
          if (active && generation === historyGeneration.current && activeHistoryUid.current === ownerUid) {
            setHistoryError(error instanceof Error ? error.message : 'Could not load scan history.');
          }
        })
        .finally(() => {
          if (active && generation === historyGeneration.current) setHistoryLoading(false);
        });
    } else {
      setHistoryLoading(false);
    }
    return () => {
      active = false;
      controller.abort();
      loadMoreController.current?.abort();
    };
  }, [user, searchParams, historyReloadToken, setAnalysisData]);

  const handleLoadMoreHistory = async () => {
    if (!user || !historyCursor || historyLoadingMore) return;
    const ownerUid = user.uid;
    const generation = historyGeneration.current;
    const myLoadMoreGen = ++loadMoreGeneration.current;
    loadMoreController.current?.abort();
    const controller = new AbortController();
    loadMoreController.current = controller;
    setHistoryLoadingMore(true);
    try {
      const token = await user.getIdToken();
      if (controller.signal.aborted || activeHistoryUid.current !== ownerUid || generation !== historyGeneration.current) return;
      const response = await fetch(`/api/history?view=summary&limit=25&cursor=${encodeURIComponent(historyCursor)}`, {
        headers: { Authorization: `Bearer ${token}` },
        signal: controller.signal,
      });
      if (response.status === 409 && (await response.json().catch(() => null))?.code === 'history_changed') {
        if (
          !controller.signal.aborted &&
          activeHistoryUid.current === ownerUid &&
          generation === historyGeneration.current &&
          myLoadMoreGen === loadMoreGeneration.current
        ) {
          setSelectedScanId(null);
          setAnalysisData(null);
          setHistoryReloadToken(value => value + 1);
        }
        return;
      }
      if (!response.ok) throw new Error('Could not load older scan history. Retry.');
      const page: { items: HistoryItem[]; nextCursor: string | null } = await response.json();
      if (
        controller.signal.aborted ||
        activeHistoryUid.current !== ownerUid ||
        generation !== historyGeneration.current ||
        myLoadMoreGen !== loadMoreGeneration.current
      ) return;
      setRecentScans(current => {
        const known = new Set(current.map(item => item.id));
        return [...current, ...page.items.filter(item => !known.has(item.id))];
      });
      setHistoryCursor(page.nextCursor);
      setHistoryError(null);
    } catch (error) {
      if (controller.signal.aborted) return;
      if (
        activeHistoryUid.current === ownerUid &&
        generation === historyGeneration.current &&
        myLoadMoreGen === loadMoreGeneration.current
      ) {
        setHistoryError(error instanceof Error ? error.message : 'Could not load older scan history.');
      }
    } finally {
      if (generation === historyGeneration.current && myLoadMoreGen === loadMoreGeneration.current) {
        setHistoryLoadingMore(false);
      }
    }
  };

  useEffect(() => {
    const nextUid = user?.uid ?? null;
    const prevUid = prevUidRef.current;
    prevUidRef.current = nextUid;
    activeScanController.current?.abort();
    enrichController.current?.abort();
    scanGeneration.current++;
    fileReadGeneration.current++;
    if (prevUid !== null) {
      pendingScanAfterAuth.current = null;
      awaitAuthForPendingScan.current = false;
      setOpenAuthModal(false);
    }
    detailController.current?.abort();
    detailGeneration.current++;
    scanKey.current = null;
    enrichKey.current = null;
    pendingEnrichType.current = null;
    setSelectedScanId(null);
    if (prevUid !== null || !awaitAuthForPendingScan.current) {
      setImagePreviewUrl(null);
    }
    setConfirmClearAll(false);
    setPendingDeleteScan(null);
    setClearingHistory(false);
    setDeletingScanIds([]);
    setHistorySearch('');
    setIsLoading(false);
    setError(null);
    return () => {
      activeScanController.current?.abort();
      enrichController.current?.abort();
      detailController.current?.abort();
    };
  }, [user?.uid]);

  const saveToHistory = useCallback((data: ProductAnalysisOutput & { scanId?: string }, _previewUrl: string | null) => {
    const id = data.scanId || crypto.randomUUID();
    const entry: HistoryItem = {
      id,
      timestamp: Date.now(),
      productName: data.productName,
      brand: data.brand,
      rating: data.rating,
      novaGroup: data.novaGroup,
      data,
    };
    setRecentScans(prev => [entry, ...prev.filter(item => item.id !== id)]);
  }, []);

  // Show elapsed time only; request duration varies with image decoding and AI response.
  useEffect(() => {
    if (!isLoading) {
      setElapsedSeconds(0);
      return;
    }

    const startTime = Date.now();
    const interval = setInterval(() => {
      setElapsedSeconds(Math.floor((Date.now() - startTime) / 1000));
    }, 1000);

    return () => clearInterval(interval);
  }, [isLoading]);

  const isMountedRef = useRef(true);
  // Function to stop the camera stream and release resources
  const stopCameraStream = useCallback(() => {
    cameraRequestGeneration.current++;
    if (streamRef.current) {
      streamRef.current.getTracks().forEach((track) => track.stop());
      streamRef.current = null;
    }
    if (videoRef.current) {
      videoRef.current.srcObject = null;
    }
    if (isMountedRef.current) {
      setHasCameraPermission(null);
    }
  }, []);

  // Cleanup camera on component unmount
  useEffect(() => {
    isMountedRef.current = true;
    return () => {
      isMountedRef.current = false;
      stopCameraStream();
    };
  }, [stopCameraStream]);
  
  const getCameraPermission = useCallback(async () => {
    const requestGeneration = ++cameraRequestGeneration.current;
    if (!navigator.mediaDevices?.getUserMedia) {
        setHasCameraPermission(false);
        toast({
            variant: 'destructive',
            title: 'Camera Not Supported',
            description: 'Your browser does not support camera access. Please use the upload option.',
        });
        return;
    }
    
    // Prefer the rear-facing camera for scanning product labels on mobile
    const videoConstraints = {
      video: { facingMode: 'environment' }
    };

    try {
      const stream = await navigator.mediaDevices.getUserMedia(videoConstraints);
      // ponytail: prevent camera hardware leak if user switched tabs or unmounted while permission dialog was open
      if (!isMountedRef.current || requestGeneration !== cameraRequestGeneration.current || activeTabRef.current !== 'camera') {
        stream.getTracks().forEach((track) => track.stop());
        return;
      }
      streamRef.current = stream;
      if (videoRef.current) {
        videoRef.current.srcObject = stream;
      }
      setHasCameraPermission(true);
    } catch (err) {
      console.warn('Failed to get rear camera, trying default camera:', err);
      if (requestGeneration !== cameraRequestGeneration.current) return;
      try {
        const stream = await navigator.mediaDevices.getUserMedia({ video: true });
        if (!isMountedRef.current || requestGeneration !== cameraRequestGeneration.current || activeTabRef.current !== 'camera') {
          stream.getTracks().forEach((track) => track.stop());
          return;
        }
        streamRef.current = stream;
        if (videoRef.current) {
          videoRef.current.srcObject = stream;
        }
        setHasCameraPermission(true);
      } catch (fallbackErr) {
        if (requestGeneration !== cameraRequestGeneration.current) return;
        console.error('Error accessing any camera:', fallbackErr);
        setHasCameraPermission(false);
        toast({
          variant: 'destructive',
          title: 'Camera Access Denied',
          description: 'Could not access camera. Please enable permissions in your browser settings.',
        });
      }
    }
  }, [toast]);
  
  const handleTabChange = useCallback((value: string) => {
    activeTabRef.current = value;
    if (value === 'camera') {
      // If no stream is active, start camera (permission may be true but stream stopped)
      if (!streamRef.current) {
        getCameraPermission();
      }
    } else if (value !== 'camera' && streamRef.current) {
      stopCameraStream();
    }
  }, [getCameraPermission, stopCameraStream]);

  const resizeAndCompressImage = (dataUri: string, callback: (resizedUri: string) => void) => {
    const img = new window.Image();
    img.onload = () => {
      const canvas = document.createElement('canvas');
      const MAX_DIM = 1600;
      let width = img.width;
      let height = img.height;

      if (width > height) {
        if (width > MAX_DIM) {
          height *= MAX_DIM / width;
          width = MAX_DIM;
        }
      } else {
        if (height > MAX_DIM) {
          width *= MAX_DIM / height;
          height = MAX_DIM;
        }
      }

      canvas.width = width;
      canvas.height = height;
      const ctx = canvas.getContext('2d');
      if (ctx) {
        ctx.drawImage(img, 0, 0, width, height);
        callback(canvas.toDataURL('image/jpeg', 0.9));
      } else {
        callback(dataUri);
      }
    };
    img.onerror = () => {
      console.warn('Failed to load image for compression');
      callback(dataUri);
    };
    img.src = dataUri;
  };

  const processFile = (file: File | null | undefined) => {
    if (file) {
      const generation = ++fileReadGeneration.current;
      const ownerUid = activeHistoryUid.current;
      if (file.size > 10 * 1024 * 1024) {
        toast({ variant: 'destructive', title: 'Image Too Large', description: 'Choose an image smaller than 10 MB.' });
        return;
      }
      const acceptedTypes = ['image/png', 'image/jpeg', 'image/webp'];
      if (!acceptedTypes.includes(file.type)) {
        toast({
          variant: 'destructive',
          title: 'Invalid File Type',
          description: 'Please upload a PNG, JPG, or WEBP image.',
        });
        return;
      }
      const reader = new FileReader();
      reader.onload = () => {
        const dataUri = reader.result as string;
        resizeAndCompressImage(dataUri, (compressedUri) => {
          if (generation !== fileReadGeneration.current || ownerUid !== activeHistoryUid.current) return;
          setImagePreviewUrl(compressedUri);
        });
      };
      reader.onerror = () => {
        if (generation === fileReadGeneration.current) {
          toast({ variant: 'destructive', title: 'Could Not Read Image', description: 'Try selecting the image again.' });
        }
      };
      reader.readAsDataURL(file);
    }
  };

  const handleFileChange = (event: ChangeEvent<HTMLInputElement>) => {
    processFile(event.target.files?.[0]);
  };
  
  const handleDragOver = (e: DragEvent<HTMLDivElement>) => {
    e.preventDefault();
    e.stopPropagation();
  };

  const handleDragEnter = (e: DragEvent<HTMLDivElement>) => {
    e.preventDefault();
    e.stopPropagation();
    setIsDragging(true);
  };

  const handleDragLeave = (e: DragEvent<HTMLDivElement>) => {
    e.preventDefault();
    e.stopPropagation();
    setIsDragging(false);
  };

  const handleDrop = (e: DragEvent<HTMLDivElement>) => {
    e.preventDefault();
    e.stopPropagation();
    setIsDragging(false);
    processFile(e.dataTransfer.files?.[0]);
  };

  const handleCapture = () => {
    if (videoRef.current && canvasRef.current) {
      const video = videoRef.current;
      const canvas = canvasRef.current;

      if (!video.videoWidth || !video.videoHeight) {
        toast({
          variant: 'destructive',
          title: 'Camera Initializing',
          description: 'Please wait a moment for the camera feed to activate before capturing.',
        });
        return;
      }
      
      const MAX_DIM = 1600;
      let width = video.videoWidth;
      let height = video.videoHeight;
      
      if (width > height) {
        if (width > MAX_DIM) {
          height *= MAX_DIM / width;
          width = MAX_DIM;
        }
      } else {
        if (height > MAX_DIM) {
          width *= MAX_DIM / height;
          height = MAX_DIM;
        }
      }
      
      canvas.width = width;
      canvas.height = height;
      const context = canvas.getContext('2d');
      if (context) {
        context.drawImage(video, 0, 0, width, height);
        const dataUri = canvas.toDataURL('image/jpeg', 0.9);
        setImagePreviewUrl(dataUri);
        stopCameraStream();
      }
    }
  };

  const handleScan = useCallback(async (photoDataUri: string) => {
    if (!aiUploadConsent) {
      setError('Please confirm that this selected label photo can be sent for AI analysis.');
      return;
    }
    // Restrict scanning to authenticated or guest sessions
    if (!user) {
      pendingScanAfterAuth.current = photoDataUri;
      awaitAuthForPendingScan.current = false;
      setOpenAuthModal(true);
      toast({
        title: 'Authentication Required',
        description: 'Please sign in or continue as Guest to analyze food labels.',
      });
      return;
    }

    // ponytail: release camera hardware stream immediately so it doesn't run in the background during scan
    stopCameraStream();
    detailController.current?.abort();
    detailGeneration.current++;
    const ownerUid = user.uid;
    const controller = new AbortController();
    activeScanController.current?.abort();
    activeScanController.current = controller;
    const myGeneration = ++scanGeneration.current;
    const stillOwner = () =>
      !controller.signal.aborted && activeHistoryUid.current === ownerUid && scanGeneration.current === myGeneration;
    const waitBackoff = (ms: number) =>
      new Promise<void>((resolve, reject) => {
        if (controller.signal.aborted) {
          reject(new DOMException('Aborted', 'AbortError'));
          return;
        }
        const timer = setTimeout(() => {
          controller.signal.removeEventListener('abort', onAbort);
          resolve();
        }, ms);
        const onAbort = () => {
          clearTimeout(timer);
          reject(new DOMException('Aborted', 'AbortError'));
        };
        controller.signal.addEventListener('abort', onAbort, { once: true });
      });
    setIsLoading(true);
    setError(null);
    setAnalysisData(null);
    
    let lastResult: any = null;
    let lastError: any = null;

    let timedOut = false;
    const requestDeadline = setTimeout(() => {
      timedOut = true;
      controller.abort();
    }, 90_000);
    const clearDeadline = () => clearTimeout(requestDeadline);

    let token = '';
    try {
      token = await Promise.race([
        user.getIdToken(),
        new Promise<never>((_, reject) => {
          if (controller.signal.aborted) {
            reject(new DOMException('Aborted', 'AbortError'));
            return;
          }
          controller.signal.addEventListener(
            'abort',
            () => reject(new DOMException('Aborted', 'AbortError')),
            { once: true },
          );
        }),
      ]);
      if (!stillOwner()) { clearDeadline(); return; }
    } catch (tokenErr) {
      clearDeadline();
      if (!stillOwner()) return;
      if (controller.signal.aborted) {
        if (timedOut) {
          setError('The scan took too long. Your saved request can be retried safely.');
          setIsLoading(false);
        }
        return;
      }
      console.warn('Failed to retrieve user auth token:', tokenErr);
      setError('Could not verify your session. Check your connection and retry.');
      setIsLoading(false);
      return;
    }
    if (!scanKey.current || scanKey.current.uid !== ownerUid || scanKey.current.image !== photoDataUri) {
      scanKey.current = { uid: ownerUid, image: photoDataUri, key: crypto.randomUUID() };
    }
    const headers: Record<string, string> = {
      'Content-Type': 'application/json',
      'Idempotency-Key': scanKey.current.key,
    };
    if (token) {
      headers['Authorization'] = `Bearer ${token}`;
    }

    // Transparently retry up to 2 attempts on transient network glitches
    for (let attempt = 1; attempt <= 2; attempt++) {
      try {
        const response = await fetch('/api/scan', {
          method: 'POST',
          headers,
          body: JSON.stringify({ image: photoDataUri }),
          signal: controller.signal,
        });
        if (!stillOwner()) { clearDeadline(); return; }

        const data = await response.json();
        if (!stillOwner()) { clearDeadline(); return; }

        if (response.ok && data.status === 'success') {
          if (typeof data.scanId !== 'string' || !/^[a-f0-9]{64}$/.test(data.scanId)) {
            throw new Error('The server did not return a valid saved scan record. Please retry.');
          }
          setSelectedScanId(data.scanId);
          setAnalysisData(data, ownerUid);
          saveToHistory(data, photoDataUri);
          scanKey.current = null;
          clearDeadline();
          setIsLoading(false);
          return;
        }

        if (response.status === 429) {
          clearDeadline();
          setError(quotaMessage(data as Record<string, unknown>));
          setIsLoading(false);
          return;
        }

        if (response.status === 401) {
          clearDeadline();
          setOpenAuthModal(true);
          setError('Authentication required. Please sign in to scan food labels.');
          setIsLoading(false);
          return;
        }

        if (response.status === 422) {
          clearDeadline();
          scanKey.current = null;
          setError(data.error || 'The food label image was unreadable. Please upload a clearer photo.');
          setIsLoading(false);
          return;
        }

        if (scanRetryPolicy(response.status, data) === 'new-attempt') {
          scanKey.current = null;
          lastResult = data;
          break;
        }

        lastResult = data;
        lastError = new Error(data.error || `Server responded with status ${response.status}`);
        if (attempt < 2) {
          await waitBackoff(800);
        }
      } catch (e: any) {
        if (controller.signal.aborted) {
          clearDeadline();
          if (timedOut && activeHistoryUid.current === ownerUid && scanGeneration.current === myGeneration) {
            setError('The scan took too long. Your saved request can be retried safely.');
            setIsLoading(false);
          }
          return;
        }
        if (!stillOwner()) {
          clearDeadline();
          return;
        }
        lastError = e;
        if (attempt < 2) {
          try {
            await waitBackoff(800);
          } catch {
            clearDeadline();
            if (timedOut && activeHistoryUid.current === ownerUid && scanGeneration.current === myGeneration) {
              setError('The scan took too long. Your saved request can be retried safely.');
              setIsLoading(false);
            }
            return;
          }
        }
      }
    }
    clearDeadline();
    if (!stillOwner()) return;

    if (lastResult) {
      const refSuffix = typeof lastResult.requestId === 'string' && lastResult.requestId ? ` (Ref: ${lastResult.requestId.slice(0, 8)})` : '';
      setError(`${lastResult.error || 'Analysis could not be completed for this image.'}${refSuffix}`);
    } else {
      console.error('Scan failed:', lastError);
      setError('An unexpected error occurred during analysis. The AI service may be temporarily unavailable. Please try again.');
      toast({
        variant: 'destructive',
        title: 'Analysis Failed',
        description: lastError?.message || 'Could not process the image.',
      });
    }
    setIsLoading(false);
  }, [user, aiUploadConsent, toast, saveToHistory, stopCameraStream, setAnalysisData]);

  useEffect(() => {
    setAiUploadConsent(false);
  }, [imagePreviewUrl]);

  // ponytail: resume a pending scan only after React commits the authenticated user state
  useEffect(() => {
    if (!user || !awaitAuthForPendingScan.current) return;
    const pending = pendingScanAfterAuth.current;
    awaitAuthForPendingScan.current = false;
    pendingScanAfterAuth.current = null;
    if (pending) {
      void handleScan(pending);
    }
  }, [user, authResumeTick, handleScan]);
  
  const handleReset = () => {
    stopCameraStream();
    detailController.current?.abort();
    enrichController.current?.abort();
    detailGeneration.current++;
    fileReadGeneration.current++;
    scanKey.current = null;
    enrichKey.current = null;
    setSelectedScanId(null);
    setImagePreviewUrl(null);
    setAnalysisData(null);
    setError(null);
    if (fileInputRef.current) {
      fileInputRef.current.value = '';
    }
  };

  const handleSelectSample = (sample: SampleProduct) => {
    detailController.current?.abort();
    enrichController.current?.abort();
    detailGeneration.current++;
    setSelectedScanId(null);
    setError(null);
    setImagePreviewUrl(null);
    setAnalysisData(sample.data);
    toast({
      title: `Loaded ${sample.title}`,
      description: 'Demo product analysis loaded instantly.',
    });
  };

  const handleSelectHistoryItem = async (item: HistoryItem) => {
    detailController.current?.abort();
    const myDetailGen = ++detailGeneration.current;
    const myHistoryGen = historyGeneration.current;
    const myScanGen = scanGeneration.current;
    setError(null);
    setSelectedScanId(item.id);
    setImagePreviewUrl(item.imagePreviewUrl || null);
    if (item.data) {
      setIsLoading(false);
      setAnalysisData(item.data, user?.uid ?? null);
      toast({
        title: `Restored ${item.productName || 'Scan'}`,
        description: 'Loaded from your recent scan history.',
      });
      return;
    }
    if (!user) return;
    const ownerUid = user.uid;
    const controller = new AbortController();
    detailController.current = controller;
    const stillValid = () =>
      !controller.signal.aborted &&
      activeHistoryUid.current === ownerUid &&
      detailGeneration.current === myDetailGen &&
      historyGeneration.current === myHistoryGen &&
      scanGeneration.current === myScanGen;
    setIsLoading(true);
    try {
      const token = await user.getIdToken();
      if (!stillValid()) return;
      const resp = await fetch(`/api/history?id=${encodeURIComponent(item.id)}`, {
        headers: { Authorization: `Bearer ${token}` },
        signal: controller.signal,
      });
      if (!resp.ok) throw new Error('Could not load full scan report.');
      const body = await resp.json();
      if (!stillValid()) return;
      setAnalysisData(body.item, ownerUid);
      toast({
        title: `Restored ${item.productName || 'Scan'}`,
        description: 'Loaded from your recent scan history.',
      });
    } catch (err) {
      if (controller.signal.aborted) return;
      if (stillValid()) {
        setError(err instanceof Error ? err.message : 'Could not load full scan report.');
      }
    } finally {
      if (stillValid()) {
        setIsLoading(false);
      }
    }
  };

  const handleClearHistory = async () => {
    if (!user || clearingHistory) return;
    const ownerUid = user.uid;
    const generation = ++historyGeneration.current;
    loadMoreGeneration.current++;
    detailGeneration.current++;
    scanGeneration.current++;
    historyController.current?.abort();
    loadMoreController.current?.abort();
    detailController.current?.abort();
    enrichController.current?.abort();
    activeScanController.current?.abort();
    setIsLoading(false);
    setConfirmClearAll(false);
    setClearingHistory(true);
    setHistoryLoading(false);
    setHistoryLoadingMore(false);
    try {
      const token = await user.getIdToken();
      if (activeHistoryUid.current !== ownerUid || generation !== historyGeneration.current) return;
      const response = await fetch('/api/history?all=true', {
        method: 'DELETE', headers: { Authorization: `Bearer ${token}` },
      });
      if (!response.ok) throw new Error('Could not delete every scan. Refresh and retry.');
      if (activeHistoryUid.current === ownerUid && generation === historyGeneration.current) {
        scanKey.current = null;
        enrichKey.current = null;
        setRecentScans([]);
        setHistoryCursor(null);
        setHistoryError(null);
        if (selectedScanId) {
          setSelectedScanId(null);
          setAnalysisData(null);
          setImagePreviewUrl(null);
        }
        toast({ title: 'History Cleared', description: 'Your saved scans have been deleted.' });
      }
    } catch (error) {
      if (activeHistoryUid.current === ownerUid && generation === historyGeneration.current) {
        setHistoryReloadToken(current => current + 1);
        toast({ title: 'Could not clear history', description: error instanceof Error ? error.message : 'Please retry.' });
      }
    } finally {
      if (activeHistoryUid.current === ownerUid && generation === historyGeneration.current) {
        setClearingHistory(false);
      }
    }
  };

  const handleDeleteScanItem = async (item: HistoryItem) => {
    if (!user || deletingScanIds.includes(item.id)) return;
    const ownerUid = user.uid;
    const generation = historyGeneration.current;
    setPendingDeleteScan(null);
    setDeletingScanIds(prev => [...prev, item.id]);
    try {
      const token = await user.getIdToken();
      const response = await fetch(`/api/history?id=${encodeURIComponent(item.id)}`, {
        method: 'DELETE',
        headers: { Authorization: `Bearer ${token}` },
      });
      if (!response.ok) {
        const body = await response.json().catch(() => ({}));
        throw new Error(body.error || 'Could not delete scan.');
      }
      if (activeHistoryUid.current === ownerUid && generation === historyGeneration.current) {
        setRecentScans(prev => prev.filter(s => s.id !== item.id));
        if (selectedScanId === item.id) {
          setSelectedScanId(null);
          setAnalysisData(null);
          setImagePreviewUrl(null);
        }
        toast({ title: 'Scan Deleted', description: `${item.productName || 'Saved scan'} removed from server history.` });
      }
    } catch (err) {
      if (activeHistoryUid.current === ownerUid) {
        toast({
          variant: 'destructive',
          title: 'Could not delete scan',
          description: err instanceof Error ? err.message : 'Please retry.',
        });
      }
    } finally {
      setDeletingScanIds(prev => prev.filter(id => id !== item.id));
    }
  };

  const handleEnrichPanel = useCallback((panelType: 'nutrition' | 'ingredients') => {
    if (!user || !selectedScanId) {
      toast({ variant: 'destructive', title: 'Unavailable', description: 'Open a saved scan under your account to attach another panel.' });
      return;
    }
    pendingEnrichType.current = panelType;
    enrichInputRef.current?.click();
  }, [user, selectedScanId, toast]);

  const prepareUploadImageDataUri = useCallback(
    (file: File) =>
      new Promise<string>((resolve, reject) => {
        if (file.size > 10 * 1024 * 1024) {
          reject(new Error('Choose an image smaller than 10 MB.'));
          return;
        }
        const acceptedTypes = ['image/png', 'image/jpeg', 'image/webp'];
        if (!acceptedTypes.includes(file.type)) {
          reject(new Error('Please upload a PNG, JPG, or WEBP image.'));
          return;
        }
        const reader = new FileReader();
        reader.onload = () => {
          const dataUri = String(reader.result);
          resizeAndCompressImage(dataUri, compressed => resolve(compressed));
        };
        reader.onerror = () => reject(new Error('Could not read selected panel photo.'));
        reader.readAsDataURL(file);
      }),
    [],
  );

  const handleEnrichFileSelected = async (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = '';
    const panelType = pendingEnrichType.current;
    pendingEnrichType.current = null;
    const targetScanId = selectedScanId;
    if (!file || !panelType || !user || !targetScanId) return;
    const ownerUid = user.uid;
    const myGen = ++scanGeneration.current;
    enrichController.current?.abort();
    const controller = new AbortController();
    enrichController.current = controller;
    let timedOut = false;
    const timeoutId = setTimeout(() => {
      timedOut = true;
      controller.abort();
    }, 90_000);
    const stillValid = () =>
      !controller.signal.aborted && activeHistoryUid.current === ownerUid && scanGeneration.current === myGen;

    setIsLoading(true);
    setError(null);
    try {
      const dataUrl = await prepareUploadImageDataUri(file);
      if (!stillValid()) { clearTimeout(timeoutId); return; }
      const token = await user.getIdToken();
      if (!stillValid()) { clearTimeout(timeoutId); return; }

      if (
        !enrichKey.current ||
        enrichKey.current.uid !== ownerUid ||
        enrichKey.current.scanId !== targetScanId ||
        enrichKey.current.panelType !== panelType ||
        enrichKey.current.image !== dataUrl
      ) {
        enrichKey.current = { uid: ownerUid, scanId: targetScanId, panelType, image: dataUrl, key: crypto.randomUUID() };
      }

      const resp = await fetch('/api/scan/enrich', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Idempotency-Key': enrichKey.current.key,
          Authorization: `Bearer ${token}`,
        },
        body: JSON.stringify({ baseScanId: targetScanId, panelType, image: dataUrl }),
        signal: controller.signal,
      });
      const data = await resp.json();
      clearTimeout(timeoutId);
      if (!stillValid()) return;
      if (!resp.ok || data.status !== 'success') {
        if (resp.status < 500 && scanRetryPolicy(resp.status, data) === 'new-attempt') {
          enrichKey.current = null;
        }
        throw new Error(data.error || 'Could not enrich scan with extra panel.');
      }
      enrichKey.current = null;
      setAnalysisData(data, ownerUid);
      setRecentScans(prev =>
        prev.map(item => (item.id === targetScanId ? { ...item, productName: data.productName || item.productName, data } : item)),
      );
      const latestQuarantined =
        data.panelQuarantined === true ||
        (Array.isArray(data.labelDetails?.sourcePanels) &&
          data.labelDetails.sourcePanels.length > 0 &&
          data.labelDetails.sourcePanels[data.labelDetails.sourcePanels.length - 1]?.quarantined === true);
      toast(
        latestQuarantined
          ? {
              variant: 'destructive',
              title: 'Panel Quarantined',
              description: `Additional ${panelType} panel did not match this product identity or pack size and was saved unmerged.`,
            }
          : { title: 'Panel Added', description: `Merged ${panelType} panel (Revision ${data.revision ?? 2}).` },
      );
    } catch (err) {
      clearTimeout(timeoutId);
      if (controller.signal.aborted && !timedOut) return;
      if (activeHistoryUid.current === ownerUid && scanGeneration.current === myGen) {
        const msg = timedOut
          ? 'Panel upload timed out. Retry with the same photo to check completion.'
          : err instanceof Error
            ? err.message
            : 'Retry with a clearer photo.';
        toast({ variant: 'destructive', title: 'Enrichment Failed', description: msg });
      }
    } finally {
      if (activeHistoryUid.current === ownerUid && scanGeneration.current === myGen) {
        setIsLoading(false);
      }
    }
  };

  if (analysisData) {
    const comparable = recentScans
      .filter(s => s.id !== selectedScanId && Boolean(s.data))
      .map(s => ({ id: s.id, productName: s.productName || 'Saved scan', data: s.data }));
    return (
      <motion.div 
        initial={{ opacity: 0, y: 16 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.4, ease: [0.16, 1, 0.3, 1] }}
      >
        <input
          ref={enrichInputRef}
          type="file"
          accept="image/png, image/jpeg, image/webp"
          className="hidden"
          onChange={handleEnrichFileSelected}
        />
        <ResultsDisplay
          data={analysisData}
          imagePreviewUrl={imagePreviewUrl}
          comparableScans={comparable}
          onEnrichPanel={selectedScanId && user ? handleEnrichPanel : undefined}
        />
        <div className="text-center mt-10 mb-8">
          <Button onClick={handleReset} size="lg" className="rounded-full bg-foreground hover:bg-foreground/90 text-background text-xs sm:text-sm font-semibold px-7 py-3 transition-all active:scale-[0.98]">
            <RefreshCw className="mr-2 h-4 w-4" />
            Scan Another Product
          </Button>
        </div>
      </motion.div>
    );
  }

  return (
    <div className="w-full max-w-xl mx-auto space-y-6 mt-6">
      <motion.div
        initial={{ opacity: 0, y: 12 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.4 }}
      >
        <Card className="w-full bg-card border border-border shadow-sm rounded-3xl p-6 sm:p-8">
          <CardHeader className="text-center p-0 mb-6">
            <CardTitle className="text-2xl sm:text-3xl font-semibold text-foreground tracking-tight flex items-center justify-center gap-2">
                <ScanLine className="h-6 w-6 text-primary"/>
                Scan a Product
            </CardTitle>
            <CardDescription className="text-xs sm:text-sm text-muted-foreground mt-1 max-w-sm mx-auto">
              {imagePreviewUrl ? "Confirm the image is clear, then start the analysis." : "Upload a clear image of a food label or use your camera to get an instant health analysis."}
            </CardDescription>
          </CardHeader>
          <CardContent>
            <AnimatePresence mode="wait">
            {isLoading ? (
              <motion.div 
                key="loading"
                initial={{ opacity: 0 }}
                animate={{ opacity: 1 }}
                exit={{ opacity: 0 }}
                className="flex flex-col items-center justify-center space-y-6 py-12"
              >
                <div className="h-14 w-14 rounded-full border-2 border-primary/20 flex items-center justify-center">
                  <Loader2 className="h-8 w-8 animate-spin text-primary" />
                </div>
                <div className="text-center space-y-1.5 max-w-sm px-4">
                  <p className="text-base font-semibold text-foreground">Analyzing your label…</p>
                  <p className="text-xs text-muted-foreground">Analyzing food label with NVIDIA vision & nutrition reasoning models.</p>
                </div>
                <div className="text-xs text-muted-foreground" role="status" aria-live="polite">
                  {elapsedSeconds === 0 ? 'Starting analysis…' : `Waiting for a response · ${elapsedSeconds}s elapsed`}
                </div>
              </motion.div>
            ) : imagePreviewUrl ? (
              <motion.div 
                key="preview"
                initial={{ opacity: 0 }}
                animate={{ opacity: 1 }}
                exit={{ opacity: 0 }}
                className="flex flex-col items-center space-y-6 py-6"
              >
                <p className="font-semibold text-lg text-foreground">Is this image clear?</p>
                <motion.div whileHover={{ scale: 1.05 }} className="relative rounded-xl overflow-hidden border-2 border-primary/50 shadow-lg shadow-primary/20">
                  <Image 
                    src={imagePreviewUrl} 
                    alt="Selected food label preview" 
                    width={240}
                    height={240}
                    className="max-h-60 w-auto object-contain bg-black/40"
                  />
                </motion.div>
                <p className="text-sm text-muted-foreground text-center px-4">
                  A clear photo of the ingredients list & nutrition facts provides the most accurate results.
                </p>
                <label htmlFor="ai-photo-consent" className="flex w-full max-w-xl cursor-pointer items-start gap-3 rounded-2xl border border-border bg-muted/30 p-4 text-left text-sm leading-5">
                  <input
                    id="ai-photo-consent"
                    type="checkbox"
                    checked={aiUploadConsent}
                    onChange={event => setAiUploadConsent(event.target.checked)}
                    className="mt-0.5 h-4 w-4 accent-primary"
                  />
                  <span>I agree to send this photo to EatInformed’s server and AI provider for label extraction. The result is saved under my signed-in or guest account.</span>
                </label>
                <div className="flex w-full justify-center space-x-4 pt-4">
                  <Button variant="outline" onClick={handleReset} className="rounded-full border-border bg-card hover:bg-muted text-foreground text-xs font-semibold px-5 py-2">
                    <RefreshCw className="mr-1.5 h-3.5 w-3.5" />
                    Try Again
                  </Button>
                  <Button onClick={() => handleScan(imagePreviewUrl!)} disabled={!aiUploadConsent} className="rounded-full bg-foreground hover:bg-foreground/90 text-background text-xs font-semibold px-5 py-2">
                    <ScanLine className="mr-1.5 h-3.5 w-3.5" />
                    Analyze Label
                  </Button>
                </div>
              </motion.div>
            ) : (
              <motion.div key="upload" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }}>
                <Tabs defaultValue="upload" className="w-full" onValueChange={handleTabChange}>
                  <TabsList className="grid w-full grid-cols-2 bg-muted/50 border border-border rounded-full p-1 max-w-xs mx-auto mb-6">
                    <TabsTrigger value="upload" className="rounded-full data-[state=active]:bg-card data-[state=active]:text-foreground text-muted-foreground text-xs font-semibold py-1.5 transition-all">
                      <UploadCloud className="mr-1.5 h-4 w-4"/> Upload
                    </TabsTrigger>
                    <TabsTrigger value="camera" className="rounded-full data-[state=active]:bg-card data-[state=active]:text-foreground text-muted-foreground text-xs font-semibold py-1.5 transition-all">
                      <Camera className="mr-1.5 h-4 w-4" /> Camera
                    </TabsTrigger>
                  </TabsList>
                  <div className="mt-8">
                    <TabsContent value="upload" className="m-0">
                        <div
                          onDragEnter={handleDragEnter}
                          onDragLeave={handleDragLeave}
                          onDragOver={handleDragOver}
                          onDrop={handleDrop}
                          className={cn(
                            "flex flex-col items-center justify-center space-y-3 p-8 sm:p-10 border-2 border-dashed rounded-2xl transition-all duration-200",
                            isDragging ? "border-primary bg-primary/10" : "border-border hover:border-foreground/30 bg-muted/20"
                          )}
                        >
                            <div className="p-3 rounded-full bg-muted text-foreground mb-1">
                              <UploadCloud className="h-6 w-6" />
                            </div>
                            <div className="text-center">
                              <Label htmlFor="file-upload" className="text-sm font-semibold text-foreground cursor-pointer hover:underline block">
                                  Click to upload label image
                              </Label>
                              <p className="text-xs text-muted-foreground mt-0.5">or drag and drop into frame</p>
                            </div>
                            <p className="text-[10px] text-muted-foreground px-2 py-0.5 bg-muted rounded-full">PNG, JPG, or WEBP</p>
                            <Input
                                id="file-upload"
                                type="file"
                                accept="image/png, image/jpeg, image/webp"
                                className="hidden"
                                onChange={handleFileChange}
                                ref={fileInputRef}
                            />
                        </div>
                    </TabsContent>
                    <TabsContent value="camera" className="m-0">
                      <div className="relative rounded-2xl overflow-hidden border border-border bg-black shadow-inner">
                        <video ref={videoRef} className="w-full aspect-video object-cover" autoPlay muted playsInline />
                        <canvas ref={canvasRef} className="hidden" />
                        
                        {/* ponytail: viewfinder frame guide overlay */}
                        {hasCameraPermission === true && (
                          <div className="absolute inset-4 pointer-events-none border-2 border-dashed border-primary/40 rounded-xl flex flex-col justify-between p-3">
                            <div className="flex justify-between items-start">
                              <div className="w-5 h-5 border-t-2 border-l-2 border-primary rounded-tl" />
                              <span className="text-[10px] font-semibold tracking-wider uppercase px-2 py-0.5 rounded-full bg-black/70 text-white/90 border border-white/10 backdrop-blur-sm">
                                Align Label In Frame
                              </span>
                              <div className="w-5 h-5 border-t-2 border-r-2 border-primary rounded-tr" />
                            </div>
                            <div className="flex justify-between items-end">
                              <div className="w-5 h-5 border-b-2 border-l-2 border-primary rounded-bl" />
                              <div className="w-5 h-5 border-b-2 border-r-2 border-primary rounded-br" />
                            </div>
                          </div>
                        )}

                        {hasCameraPermission === false && (
                            <div className="p-6">
                              <Alert variant="destructive">
                                  <AlertCircle className="h-4 w-4" />
                                  <AlertTitle>Camera Access Required</AlertTitle>
                                  <AlertDescription>
                                    Please allow camera access in your browser settings to scan with your camera.
                                  </AlertDescription>
                              </Alert>
                            </div>
                        )}
                         {hasCameraPermission === true && (
                             <div className="absolute bottom-4 left-0 right-0 flex justify-center">
                                <Button onClick={handleCapture} size="lg" className="rounded-full shadow-lg shadow-black/50 backdrop-blur-md bg-primary/90 hover:bg-primary border border-white/20 hover:scale-105 transition-transform">
                                    <Camera className="mr-2 h-5 w-5" /> Capture Label
                                </Button>
                             </div>
                         )}
                         {hasCameraPermission === null && (
                            <div className="absolute inset-0 flex flex-col items-center justify-center bg-black/60 backdrop-blur-sm">
                                <Loader2 className="h-8 w-8 animate-spin text-primary mb-4" />
                                <p className="text-sm text-white/80">Requesting camera access...</p>
                            </div>
                         )}
                      </div>
                    </TabsContent>
                  </div>
                </Tabs>

                {/* 1-click sample demo labels */}
                <div className="mt-8 pt-6 border-t border-border">
                  <div className="flex items-center gap-1.5 justify-center mb-3 text-xs font-semibold uppercase tracking-wider text-muted-foreground">
                    <Sparkles className="w-3.5 h-3.5 text-primary" />
                    <span>Or try an instant sample label</span>
                  </div>
                  <div className="grid grid-cols-1 sm:grid-cols-3 gap-2.5">
                    {SAMPLE_PRODUCTS.map((sample) => (
                      <button
                        key={sample.id}
                        type="button"
                        onClick={() => handleSelectSample(sample)}
                        className="flex flex-col items-start p-3 rounded-2xl border border-border bg-muted/30 hover:bg-muted/80 transition-all text-left group"
                      >
                        <span className="text-xs font-semibold text-foreground group-hover:text-primary transition-colors">
                          {sample.title}
                        </span>
                        <span className="text-[11px] text-muted-foreground line-clamp-1 mt-0.5">
                          {sample.subtitle}
                        </span>
                        <span className={cn("text-[10px] mt-2 px-2 py-0.5 rounded-full border font-semibold", sample.badgeColor)}>
                          {sample.badge}
                        </span>
                      </button>
                    ))}
                  </div>
                </div>
              </motion.div>
            )}
            </AnimatePresence>

            {error && (
                <motion.div initial={{ opacity: 0, y: 10 }} animate={{ opacity: 1, y: 0 }} className="mt-5">
                  <Alert variant="destructive" className="bg-destructive/10 border-destructive/20 text-foreground">
                      <AlertCircle className="h-4 w-4" />
                      <AlertTitle className="text-xs font-semibold">Analysis Notice</AlertTitle>
                      <AlertDescription className="text-xs text-muted-foreground mt-0.5">{error}</AlertDescription>
                  </Alert>
                </motion.div>
            )}
          </CardContent>
        </Card>
      </motion.div>

      {/* Account-scoped scan history */}
      {!imagePreviewUrl && !isLoading && (historyLoading || historyError || recentScans.length > 0) && (
        <motion.div
          initial={{ opacity: 0, y: 10 }}
          animate={{ opacity: 1, y: 0 }}
          className="w-full bg-card border border-border rounded-3xl p-5 sm:p-6 shadow-sm"
        >
          <div className="flex items-center justify-between mb-4 px-1">
            <div className="flex items-center gap-2">
              <History className="w-4 h-4 text-primary" />
              <h3 className="text-sm font-semibold text-foreground">Recent Scans</h3>
              <span className="text-[10px] px-2 py-0.5 rounded-full bg-muted text-muted-foreground font-mono">
                {recentScans.length}
              </span>
            </div>
            {recentScans.length > 0 && (
              <Button
                variant="ghost"
                size="sm"
                disabled={clearingHistory}
                onClick={() => setConfirmClearAll(true)}
                className="h-7 px-2.5 text-xs text-muted-foreground hover:text-destructive hover:bg-destructive/10 rounded-full transition-colors"
              >
                <Trash2 className="w-3.5 h-3.5 mr-1" />
                {clearingHistory ? 'Clearing…' : 'Delete all history'}
              </Button>
            )}
          </div>
          {recentScans.length > 0 && (
            <div className="mb-3 space-y-1">
              <Input
                value={historySearch}
                onChange={e => setHistorySearch(e.target.value)}
                placeholder="Search loaded scans by product or brand..."
                aria-label="Search loaded scans"
                className="h-9 text-xs rounded-xl"
              />
              <p className="text-[11px] text-muted-foreground px-1">
                Searches loaded scan summaries{historyCursor ? ' (load older scans for full history)' : ''}.
              </p>
            </div>
          )}
          {historyLoading && recentScans.length === 0 && <p className="py-5 text-center text-sm text-muted-foreground">Loading scan history…</p>}
          {historyError && <div role="alert" className="mb-3 flex items-center justify-between gap-3 text-sm text-destructive">
            <span>{historyError}</span>
            <Button variant="outline" size="sm" onClick={() => setHistoryReloadToken(value => value + 1)}>Retry</Button>
          </div>}
          {!historyLoading && !historyError && recentScans.length === 0 && <p className="py-5 text-center text-sm text-muted-foreground">No completed scans are saved to this account yet.</p>}
          <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
            {recentScans
              .filter(scan => {
                const q = historySearch.trim().toLowerCase();
                if (!q) return true;
                return (
                  (scan.productName || '').toLowerCase().includes(q) ||
                  (scan.brand || '').toLowerCase().includes(q)
                );
              })
              .map((scan) => {
                const isDeleting = deletingScanIds.includes(scan.id);
                return (
                  <div
                    key={scan.id}
                    className="flex items-center justify-between p-2.5 pl-3.5 rounded-2xl border border-border bg-muted/20 hover:bg-muted/60 transition-all group"
                  >
                    <button
                      type="button"
                      onClick={() => handleSelectHistoryItem(scan)}
                      className="min-w-0 pr-2 flex-1 text-left"
                    >
                      <p className="text-xs font-semibold text-foreground truncate group-hover:text-primary transition-colors">
                        {scan.productName}
                      </p>
                      <p className="text-[11px] text-muted-foreground truncate mt-0.5">
                        {scan.brand ? `${scan.brand} - ` : ''}{new Date(scan.timestamp).toLocaleDateString()}
                      </p>
                    </button>
                    <div className="flex items-center gap-1.5 shrink-0">
                      {scan.novaGroup && (
                        <span className="text-[10px] font-bold px-2 py-0.5 rounded-full bg-muted text-foreground border border-border">
                          NOVA {scan.novaGroup}
                        </span>
                      )}
                      <span className={cn(
                        "text-xs font-bold px-2.5 py-0.5 rounded-full border",
                        scan.rating === null ? "bg-muted text-muted-foreground border-border" :
                        scan.rating >= 4 ? "bg-emerald-500/10 text-emerald-600 dark:text-emerald-400 border-emerald-500/25" :
                        scan.rating >= 2.5 ? "bg-amber-500/10 text-amber-600 dark:text-amber-400 border-amber-500/25" :
                        "bg-rose-500/10 text-rose-600 dark:text-rose-400 border-rose-500/25"
                      )}>
                        {scan.rating !== null ? `${scan.rating.toFixed(1)} / 5` : 'Unrated'}
                      </span>
                      <Button
                        type="button"
                        variant="ghost"
                        size="icon"
                        disabled={isDeleting || clearingHistory}
                        aria-label={`Delete ${scan.productName || 'scan'}`}
                        onClick={() => setPendingDeleteScan(scan)}
                        className="h-7 w-7 rounded-full text-muted-foreground hover:text-destructive hover:bg-destructive/10"
                      >
                        <Trash2 className="w-3.5 h-3.5" />
                      </Button>
                    </div>
                  </div>
                );
              })}
          </div>
          {historyCursor && (
            <Button variant="outline" onClick={handleLoadMoreHistory} disabled={historyLoadingMore} className="mt-4 w-full rounded-full">
              {historyLoadingMore && <Loader2 className="mr-2 h-4 w-4 animate-spin" />}
              Load older scans
            </Button>
          )}
        </motion.div>
      )}

      {/* Auth Gate Dialog for unauthenticated scans */}
      <Dialog
        open={openAuthModal}
        onOpenChange={(open) => {
          setOpenAuthModal(open);
          if (!open && !awaitAuthForPendingScan.current) {
            pendingScanAfterAuth.current = null;
          }
        }}
      >
        <DialogContent className="sm:max-w-md p-6">
          <DialogHeader>
            <DialogTitle className="text-xl font-bold tracking-tight">Authentication Required</DialogTitle>
            <DialogDescription className="text-sm text-muted-foreground">
              Sign in with Google, Email, or Guest Mode to analyze food labels and track nutrition.
            </DialogDescription>
          </DialogHeader>
          <AuthForm
            initialTab="login"
            onAuthSuccess={() => {
              awaitAuthForPendingScan.current = true;
              setOpenAuthModal(false);
              setAuthResumeTick((t) => t + 1);
            }}
          />
        </DialogContent>
      </Dialog>

      <Dialog open={confirmClearAll} onOpenChange={setConfirmClearAll}>
        <DialogContent className="sm:max-w-md p-6">
          <DialogHeader>
            <DialogTitle className="text-lg font-bold">Delete All Server History?</DialogTitle>
            <DialogDescription className="text-sm text-muted-foreground">
              This permanently removes all saved scans from your server account history. This cannot be undone. Your quota and lifetime scan count remain unchanged.
            </DialogDescription>
          </DialogHeader>
          <div className="flex justify-end gap-2 mt-4">
            <Button variant="outline" onClick={() => setConfirmClearAll(false)} disabled={clearingHistory}>
              Cancel
            </Button>
            <Button variant="destructive" onClick={handleClearHistory} disabled={clearingHistory}>
              {clearingHistory ? 'Deleting…' : 'Delete All History'}
            </Button>
          </div>
        </DialogContent>
      </Dialog>

      <Dialog open={Boolean(pendingDeleteScan)} onOpenChange={open => { if (!open) setPendingDeleteScan(null); }}>
        <DialogContent className="sm:max-w-md p-6">
          <DialogHeader>
            <DialogTitle className="text-lg font-bold">Delete Saved Scan?</DialogTitle>
            <DialogDescription className="text-sm text-muted-foreground">
              Permanently remove &ldquo;{pendingDeleteScan?.productName || 'this scan'}&rdquo; from your server scan history?
            </DialogDescription>
          </DialogHeader>
          <div className="flex justify-end gap-2 mt-4">
            <Button variant="outline" onClick={() => setPendingDeleteScan(null)}>
              Cancel
            </Button>
            <Button variant="destructive" onClick={() => { if (pendingDeleteScan) void handleDeleteScanItem(pendingDeleteScan); }}>
              Delete Scan
            </Button>
          </div>
        </DialogContent>
      </Dialog>
    </div>
  );
}
