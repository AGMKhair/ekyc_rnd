import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        primarySwatch: Colors.indigo,
        scaffoldBackgroundColor: Colors.grey.shade100,
      ),
      home: const EkycRndScreen(),
    );
  }
}

class EkycRndScreen extends StatefulWidget {
  const EkycRndScreen({super.key});
  @override
  State<EkycRndScreen> createState() => _EkycRndScreenState();
}

class _EkycRndScreenState extends State<EkycRndScreen> {
  File? selectedFile;
  bool isLoading = false;

  Future<void> pickImage(ImageSource source) async {
    // 1️⃣ Permission check
    if (source == ImageSource.camera) {
      final status = await Permission.camera.request();
      if (!status.isGranted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Camera permission is required")),
        );
        return;
      }
    } else if (source == ImageSource.gallery) {
      final status = Platform.isAndroid
          ? await Permission.storage.request()
          : await Permission.photos.request();

      if (!status.isGranted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Gallery permission is required")),
        );
        return;
      }
    }

    // 2️⃣ Pick image
    final picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: source,
      maxWidth: 1080,
      maxHeight: 1080,
    );
    if (image == null) return;

    setState(() => selectedFile = File(image.path));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("eKYC R&D Validator"),
        centerTitle: true,
        elevation: 1,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              if (selectedFile != null)
                Card(
                  elevation: 5,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12)),
                  clipBehavior: Clip.hardEdge,
                  child: Image.file(selectedFile!, height: 250, fit: BoxFit.cover),
                ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ElevatedButton.icon(
                    onPressed: () => pickImage(ImageSource.camera),
                    icon: const Icon(Icons.camera_alt),
                    label: const Text("Camera"),
                    style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12)),
                  ),
                  const SizedBox(width: 15),
                  ElevatedButton.icon(
                    onPressed: () => pickImage(ImageSource.gallery),
                    icon: const Icon(Icons.photo_library),
                    label: const Text("Gallery"),
                    style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 30),
              if (selectedFile != null)
                NIDSelfieValidationWidget(file: selectedFile!),
            ],
          ),
        ),
      ),
    );
  }
}

class NIDSelfieValidationWidget extends StatefulWidget {
  final File file;
  const NIDSelfieValidationWidget({super.key, required this.file});
  @override
  State<NIDSelfieValidationWidget> createState() => _NIDSelfieValidationWidgetState();
}

class _NIDSelfieValidationWidgetState extends State<NIDSelfieValidationWidget> {
  bool loading = false;
  String result = "";
  Map<String, bool> detailStatus = {};

  // =================== NID OCR Validation ===================
  Future<void> validateNID() async {
    setState(() => loading = true);

    final quality = await ImageQualityValidator.validate(widget.file);
    final ocrText = await extractText(widget.file);
    final nidDetail = validateBangladeshNIDDetails(ocrText);

    setState(() {
      loading = false;
      result = (quality.isValid && nidDetail['final']!) ? "✅ VALID NID" : "❌ INVALID / RETAKE";
      detailStatus = {
        'Image Quality': quality.isValid,
        'Blurry': !quality.isBlurry,
        'Too Dark': !quality.isTooDark,
        'Too Bright': !quality.isTooBright,
        'Glare': !quality.hasGlare,
        'Low Resolution': !quality.isLowResolution,
        'NID Number': nidDetail['nidNumber']!,
        'DOB': nidDetail['dob']!,
        'English Keywords': nidDetail['englishKeywords']!,
        'Length >80': nidDetail['length']!,
      };
    });
  }

  // =================== Selfie Validation ===================
  Future<void> validateSelfie() async {
    setState(() => loading = true);

    final quality = await ImageQualityValidator.validate(widget.file);
    final faceOk = await hasSingleFace(widget.file);
    final selfieValid = quality.isValid && faceOk;

    setState(() {
      loading = false;
      result = selfieValid
          ? "✅ SELFIE VERIFIED (Good Quality & 1 Face)"
          : "❌ SELFIE INVALID";

      detailStatus = {
        'Image Quality': quality.isValid,
        'Blurry': !quality.isBlurry,
        'Too Dark': !quality.isTooDark,
        'Too Bright': !quality.isTooBright,
        'Glare': !quality.hasGlare,
        'Low Resolution': !quality.isLowResolution,
        'Face Check': faceOk,
      };
    });
  }

  // =================== OCR Text Extraction ===================
  Future<String> extractText(File file) async {
    final textRecognizer = TextRecognizer(script: TextRecognitionScript.latin);
    final inputImage = InputImage.fromFile(file);
    final recognizedText = await textRecognizer.processImage(inputImage);
    await textRecognizer.close();
    return recognizedText.text;
  }

  Map<String, bool> validateBangladeshNIDDetails(String text) {
    int score = 0;
    String lower = text.toLowerCase();
    bool nidNumber = false, dob = false, englishKeywords = false, lengthOk = false;

    final nidRegex = RegExp(r'\b\d{10}|\d{13}|\d{17}\b');
    if (nidRegex.hasMatch(text)) { score++; nidNumber = true; }

    final dobRegex1 = RegExp(r'\b\d{2}/\d{2}/\d{4}\b');
    final dobRegex2 = RegExp(r'\b\d{2}\s[a-zA-Z]{3,9}\s\d{4}\b');
    if (dobRegex1.hasMatch(text) || dobRegex2.hasMatch(text)) { score++; dob = true; }

    List<String> engWords = ["national id","date of birth","birth","father","mother"];
    for(var w in engWords){ if(lower.contains(w)){score++; englishKeywords=true; break;} }

    if(text.contains("বাংলাদেশ") || lower.contains("bangladesh")){score++;}

    if(text.length>80){score++; lengthOk=true;}

    return {
      'final': score >= 4,
      'nidNumber': nidNumber,
      'dob': dob,
      'englishKeywords': englishKeywords,
      'length': lengthOk,
    };
  }

  // =================== Face Detection ===================
  Future<bool> hasSingleFace(File file) async {
    final faceDetector = FaceDetector(
        options: FaceDetectorOptions(performanceMode: FaceDetectorMode.accurate));
    final inputImage = InputImage.fromFile(file);
    final faces = await faceDetector.processImage(inputImage);
    await faceDetector.close();
    return faces.length == 1;
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      margin: const EdgeInsets.symmetric(vertical: 10),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            ElevatedButton.icon(
              onPressed: validateNID,
              icon: const Icon(Icons.document_scanner),
              label: const Text("Validate NID OCR"),
              style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15)),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              onPressed: validateSelfie,
              icon: const Icon(Icons.face),
              label: const Text("Validate Selfie"),
              style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15)),
            ),
            const SizedBox(height: 15),
            if(loading) const CircularProgressIndicator(),
            const SizedBox(height: 10),
            if(detailStatus.isNotEmpty)
              Column(
                children: detailStatus.entries.map((e) => Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(e.key),
                    Icon(e.value ? Icons.check_circle : Icons.cancel,
                      color: e.value ? Colors.green : Colors.red,)
                  ],
                )).toList(),
              ),
            const SizedBox(height: 15),
            if(result.isNotEmpty)
              Text(result,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              )
          ],
        ),
      ),
    );
  }
}

// =================== Image Quality ===================
class ImageQualityResult {
  final bool isBlurry, isTooDark, isTooBright, hasGlare, isLowResolution;
  ImageQualityResult({
    required this.isBlurry,
    required this.isTooDark,
    required this.isTooBright,
    required this.hasGlare,
    required this.isLowResolution
  });

  bool get isValid =>
      !isBlurry && !isTooDark && !isTooBright && !hasGlare && !isLowResolution;
}

class ImageQualityValidator {
  static Future<ImageQualityResult> validate(File file) async {
    final bytes = await file.readAsBytes();
    final image = img.decodeImage(bytes);
    if(image==null) return ImageQualityResult(isBlurry: true,isTooDark:true,isTooBright:true,hasGlare:true,isLowResolution:true);

    final grayscale = img.grayscale(image);
    bool isLowResolution = image.width<800 || image.height<600;

    // Blurriness detection
    double mean=0, variance=0;
    int totalPixels = grayscale.width*grayscale.height;
    for(int y=0;y<grayscale.height;y++){
      for(int x=0;x<grayscale.width;x++){
        mean += grayscale.getPixel(x,y).r;
      }
    }
    mean/=totalPixels;

    for(int y=0;y<grayscale.height;y++){
      for(int x=0;x<grayscale.width;x++){
        variance += (grayscale.getPixel(x,y).r-mean)*(grayscale.getPixel(x,y).r-mean);
      }
    }
    variance/=totalPixels;
    bool isBlurry = variance<120;

    int dark=0,bright=0,glare=0;
    for(int y=0;y<image.height;y++){
      for(int x=0;x<image.width;x++){
        final p=image.getPixel(x,y);
        if(p.r<40 && p.g<40 && p.b<40) dark++;
        if(p.r>240 && p.g>240 && p.b>240) bright++;
        if(p.r>250 && p.g>250 && p.b>250) glare++;
      }
    }

    bool isTooDark = (dark/totalPixels)>0.4;
    bool isTooBright = (bright/totalPixels)>0.4;
    bool hasGlare = (glare/totalPixels)>0.1;

    return ImageQualityResult(
        isBlurry: isBlurry,
        isTooDark: isTooDark,
        isTooBright: isTooBright,
        hasGlare: hasGlare,
        isLowResolution: isLowResolution
    );
  }
}