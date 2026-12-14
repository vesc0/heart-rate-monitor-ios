"""Export the existing, trusted HRV forest for the Swift app and its tests."""

import argparse
import plistlib
from pathlib import Path

import joblib
import numpy as np
from sklearn.ensemble import RandomForestClassifier
from sklearn.preprocessing import StandardScaler

ROOT = Path(__file__).resolve().parents[1]
FEATURES = (
    "sdnn", "median_rr", "cv_rr", "rmssd", "pnn50", "pnn20", "mean_hr",
    "std_hr", "min_hr", "max_hr", "hr_range", "lf_power", "hf_power",
    "lf_hf_ratio", "total_power", "lf_norm", "sd1", "sd2", "sd_ratio",
)


def export_forest(artifact, destination):
    pipeline = artifact["model"]
    steps = pipeline.named_steps
    forest = steps["clf"]
    scaler = steps["scaler"]
    columns = artifact["feature_columns"]
    if (
        list(steps) != ["scaler", "clf"]
        or not isinstance(forest, RandomForestClassifier)
        or not isinstance(scaler, StandardScaler)
        or not scaler.with_mean
        or not scaler.with_std
        or list(forest.classes_) != [0, 1]
        or forest.n_features_in_ != len(FEATURES)
        or sorted(columns) != sorted(FEATURES)
    ):
        raise ValueError("Expected a standardized binary random forest with the 19 HRV features")

    trees = []
    for estimator in forest.estimators_:
        tree = estimator.tree_
        trees.append({
            "features": tree.feature.tolist(),
            "leftChildren": tree.children_left.tolist(),
            "rightChildren": tree.children_right.tolist(),
            "thresholds": tree.threshold.tolist(),
            "probabilities": tree.value[:, 0, 1].tolist(),
            "covers": tree.weighted_n_node_samples.tolist(),
        })

    # A d-feature path has SHAP integrands of degree d - 1. This order integrates
    # those polynomials exactly. Map the Gauss-Legendre rule from [-1, 1] to [0, 1].
    depth = min(len(columns), max(tree.tree_.max_depth for tree in forest.estimators_))
    points, weights = np.polynomial.legendre.leggauss(max(1, (depth + 1) // 2))
    model = {
        "version": 1,
        "metrics": list(columns),
        "means": scaler.mean_.tolist(),
        "scales": scaler.scale_.tolist(),
        "integrationPoints": ((points + 1) / 2).tolist(),
        "integrationWeights": (weights / 2).tolist(),
        "trees": trees,
    }
    destination.write_bytes(plistlib.dumps(model, fmt=plistlib.FMT_BINARY))


def export_reference_cases(artifact, destination):
    import json
    import shap

    # Synthetic feature vectors in the order above. No training records are shipped.
    values = np.array([
        [25.49, 833.33, .031, 25.10, 2.99, 47.76, 73.16, 2.27, 69.23, 78.26,
         9.03, 99.30, 137.61, .722, 236.91, 41.91, 17.88, 31.30, 1.750],
        [18, 600, .030, 15, 0, 10, 100, 3, 94, 107,
         13, 140, 20, 7, 160, 87.5, 10.61, 23.14, 2.181],
        [75, 1000, .075, 60, 42, 75, 60.5, 5, 50, 71,
         21, 1200, 900, 1.333, 2100, 57.14, 42.43, 97.21, 2.291],
        [0, 1000, 0, 0, 0, 0, 60, 0, 60, 60, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    ])
    columns = artifact["feature_columns"]
    ordered = values[:, [FEATURES.index(column) for column in columns]]
    pipeline = artifact["model"]
    probabilities = pipeline.predict_proba(ordered)[:, 1]
    explainer = shap.TreeExplainer(pipeline.named_steps["clf"])
    contributions = explainer.shap_values(pipeline.named_steps["scaler"].transform(ordered))
    cases = [
        {
            "features": dict(zip(columns, row.tolist())),
            "probability": float(probability),
            "baseline": float(explainer.expected_value[1]),
            "contributions": dict(zip(columns, shap_values[:, 1].tolist())),
        }
        for row, probability, shap_values in zip(ordered, probabilities, contributions)
    ]
    destination.write_text(json.dumps(cases, indent=2) + "\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("artifact", type=Path, help="Path to a trusted all_artifacts.joblib")
    parser.add_argument("--output", type=Path, default=ROOT / "Heart Rate Monitor/Resources/StressForest.plist")
    parser.add_argument("--reference-cases", type=Path, help="Regenerate test fixtures with Python SHAP")
    args = parser.parse_args()
    artifact = joblib.load(args.artifact)
    export_forest(artifact, args.output)
    if args.reference_cases:
        export_reference_cases(artifact, args.reference_cases)


if __name__ == "__main__":
    main()
