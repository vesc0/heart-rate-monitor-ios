# HR Monitor on device

HR Monitor measures heart rate by tap or by rear camera and estimates stress from a 60-second camera session. It runs on iOS 26 or later. Build with Xcode 26 or later, and use an iPhone with a rear camera and flash for camera measurements.

Open `Heart Rate Monitor.xcodeproj`, select the **Heart Rate Monitor** scheme, and run the app. For a physical iPhone, select your signing team in Xcode if needed. The offline build uses `com.vesco.Heart-Rate-Monitor.OnDevice`, which lets it run alongside the original app with its own measurement history.

## Using the app

- **Measure** offers a tap session, a short camera session for BPM, and a longer camera session for stress. The stress result shows a percentage, a Low, Moderate, or High label, and the features that raised or lowered the estimate.
- **Stats** shows saved measurements and trends. Open a stress measurement to revisit its explanation and SHAP values.
- **Settings** controls the theme and optional Apple Health export. Apple Health receives BPM and timestamps with permission. The app's measurement history lives in protected local storage and is excluded from device backups.
- There are no accounts or profile fields. The trained model uses 19 features derived from beat timing, and the activity label you select is used in history.

Stress scores are wellness estimates. The model was trained on chest ECG data in a lab protocol, while the app measures pulse timing from the camera.

## How stress estimation works

`HRVFeatures.swift` extracts the same 19 features as the training pipeline. `StressForest.plist` bundles the original fitted scaler and 200-tree random forest. Swift traverses the same trees as the server did and computes path-dependent TreeSHAP from their weighted training counts. The app shows the six largest visible contributions in percentage points.

When Apple Intelligence is available, the app asks the [on-device Foundation Model](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel) to put the strongest influences into plain language. The score, contributors, and generic explanation are available immediately. If the app saves the result while the text is still being generated, the saved entry has the generic explanation.

## Model updates and tests

The bundled model was exported from `HeartRateMonitorAPI/ml_models/all_artifacts.joblib`, SHA-256 `1b9afedb61cc01f5c5840c034429a2d3c26e93c30d1d809cd038785252021df6`. The training repository contains the same artifact. To regenerate the bundle and the synthetic Python reference cases, use the trusted artifact and an environment with compatible versions of scikit-learn, joblib, NumPy, and SHAP.

```bash
python tools/export_stress_forest.py ../HeartRateMonitorAPI/ml_models/all_artifacts.joblib \
  --reference-cases 'Heart Rate MonitorTests/StressReferenceCases.json'
```

Run the tests with **Product → Test** in Xcode. They check HRV feature parity with the training pipeline, prediction and per-feature TreeSHAP parity with Python, and migration and reload of measurement history.
