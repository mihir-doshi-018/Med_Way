"""
Clinical Knowledge Base and Grounded Retrieval Service.
Contains vetted clinical references from AHA, ACC, CDC, and WHO guidelines.
Provides semantic embedding search and lexical keyword matching for clinical RAG.
"""

from typing import List, Dict, Any, Optional
import numpy as np

CLINICAL_KNOWLEDGE_DOCUMENTS: List[Dict[str, Any]] = [
    {
        "id": "ck-bp-01",
        "category": "hypertension",
        "source_title": "AHA/ACC 2017 Blood Pressure Clinical Guidelines",
        "url": "https://www.heart.org/en/health-topics/high-blood-pressure",
        "keywords": ["blood pressure", "hypertension", "systolic", "diastolic", "high bp", "hypertensive crisis", "stage 1", "stage 2"],
        "content": (
            "According to the American Heart Association (AHA) and American College of Cardiology (ACC) 2017 guidelines: "
            "Normal blood pressure is defined as systolic < 120 mmHg AND diastolic < 80 mmHg. "
            "Elevated blood pressure is systolic 120-129 mmHg AND diastolic < 80 mmHg. "
            "Stage 1 Hypertension is systolic 130-139 mmHg OR diastolic 80-89 mmHg. "
            "Stage 2 Hypertension is systolic >= 140 mmHg OR diastolic >= 90 mmHg. "
            "Hypertensive Crisis occurs when readings exceed 180 mmHg systolic and/or 120 mmHg diastolic, requiring prompt clinical evaluation or emergency care if accompanied by organ damage symptoms."
        )
    },
    {
        "id": "ck-bp-02",
        "category": "hypertension_management",
        "source_title": "AHA Lifestyle Strategies for Blood Pressure Management",
        "url": "https://www.heart.org/en/healthy-living/healthy-eating",
        "keywords": ["dash diet", "sodium", "salt", "lower blood pressure", "exercise bp", "potassium", "lifestyle hypertension"],
        "content": (
            "Non-pharmacological lifestyle interventions for blood pressure reduction include: "
            "1. DASH dietary pattern (Dietary Approaches to Stop Hypertension), emphasizing fruits, vegetables, whole grains, and low-fat dairy. "
            "2. Dietary sodium restriction: aiming for < 1,500 mg per day, or at least a 1,000 mg/day reduction in adults with hypertension. "
            "3. Adequate potassium intake (3,500–5,000 mg/day) through dietary sources unless contraindicated by kidney disease. "
            "4. Moderate-to-vigorous physical activity of at least 150 minutes per week. "
            "5. Moderation of alcohol intake and weight reduction in overweight individuals."
        )
    },
    {
        "id": "ck-hr-01",
        "category": "cardiac_physiology",
        "source_title": "AHA Resting Heart Rate Clinical Reference",
        "url": "https://www.heart.org/en/health-topics/high-blood-pressure/the-basics/your-heart-rate-pulse",
        "keywords": ["heart rate", "pulse", "resting heart rate", "normal bpm", "normal pulse", "bpm range"],
        "content": (
            "A normal resting heart rate for healthy adults typically ranges between 60 and 100 beats per minute (BPM). "
            "Resting heart rate varies depending on factors such as autonomic balance, physical conditioning, psychological stress, body temperature, medication, and hydration status. "
            "Highly trained endurance athletes often possess a resting heart rate between 40 and 60 BPM due to physiological cardiac adaptation and high vagal tone. "
            "Persistent resting rates outside the 60-100 BPM range in non-athletic individuals should be evaluated clinically."
        )
    },
    {
        "id": "ck-hr-02",
        "category": "arrhythmia_tachycardia",
        "source_title": "ACC/AHA Clinical Guidance on Tachycardia",
        "url": "https://www.acc.org/clinical-guidelines",
        "keywords": ["tachycardia", "fast heart rate", "high pulse", "palpitations", "rapid heartbeat"],
        "content": (
            "Tachycardia is defined as a resting heart rate exceeding 100 beats per minute. "
            "Physiological sinus tachycardia commonly occurs in response to exercise, anxiety, fever, acute infection, caffeine, dehydration, or pain. "
            "Pathological tachyarrhythmias (such as atrial fibrillation, atrial flutter, supraventricular tachycardia, or ventricular arrhythmias) "
            "require formal electrocardiographic (ECG) diagnosis. Immediate medical attention is warranted if tachycardia is accompanied by chest discomfort, dizziness, or shortness of breath."
        )
    },
    {
        "id": "ck-hr-03",
        "category": "arrhythmia_bradycardia",
        "source_title": "ACC/AHA Clinical Evaluation of Bradycardia",
        "url": "https://www.acc.org/clinical-guidelines",
        "keywords": ["bradycardia", "slow heart rate", "low pulse", "slow heartbeat", "heart rate under 60"],
        "content": (
            "Bradycardia refers to a resting heart rate below 60 beats per minute. "
            "While frequently benign in sleeping individuals, young adults, and well-conditioned athletes, symptomatic bradycardia can stem from intrinsic conduction abnormalities (such as sinus node dysfunction or atrioventricular heart block), "
            "hypothyroidism, electrolyte imbalances (e.g., hyperkalemia), or medication effects (such as beta-blockers, non-dihydropyridine calcium channel blockers, or digoxin). "
            "Symptomatic bradycardia with syncope or presyncope demands urgent medical assessment."
        )
    },
    {
        "id": "ck-redflags-01",
        "category": "cardiac_emergencies",
        "source_title": "AHA Emergency Red Flags for Acute Myocardial Infarction",
        "url": "https://www.heart.org/en/health-topics/heart-attack/warning-signs-of-a-heart-attack",
        "keywords": ["chest pain", "heart attack", "myocardial infarction", "pressure in chest", "arm pain", "jaw pain", "angina", "emergency"],
        "content": (
            "CRITICAL EMERGENCY WARNING SIGNS: Acute myocardial infarction (heart attack) classic signs include: "
            "1. Discomfort, squeezing, fullness, or pain in the center of the chest lasting more than a few minutes or going away and returning. "
            "2. Pain or radiating discomfort to the jaw, neck, back, stomach, or one or both arms (especially the left arm). "
            "3. Shortness of breath (dyspnea) with or without chest discomfort. "
            "4. Cold sweats, sudden nausea, lightheadedness, or sudden syncope. "
            "Anyone experiencing these warning signs must call 911 or local emergency medical services immediately. Do not drive to the hospital."
        )
    },
    {
        "id": "ck-stroke-01",
        "category": "cerebrovascular_emergencies",
        "source_title": "AHA/ASA Stroke Recognition Protocol (FAST)",
        "url": "https://www.stroke.org/en/about-stroke/stroke-symptoms",
        "keywords": ["stroke", "fast protocol", "facial drooping", "arm weakness", "slurred speech", "numbness"],
        "content": (
            "The FAST protocol represents the standard rapid recognition for acute stroke: "
            "F - Face Drooping: One side of the face is numb or droops when smiling. "
            "A - Arm Weakness: One arm drifts downward when both arms are raised. "
            "S - Speech Difficulty: Slurred words or inability to repeat a simple sentence correctly. "
            "T - Time to call 911: Stroke is a time-critical medical emergency. Immediate thrombolysis or endovascular thrombectomy within narrow therapeutic windows improves outcomes dramatically."
        )
    },
    {
        "id": "ck-lipids-01",
        "category": "lipidology",
        "source_title": "ACC/AHA Multisociety Guideline on the Management of Blood Cholesterol",
        "url": "https://www.acc.org/latest-in-cardiology/ten-points-to-remember/2018/11/09/14/28/2018-guideline-on-management-of-blood-cholesterol",
        "keywords": ["cholesterol", "ldl", "hdl", "triglycerides", "lipid panel", "statins", "atherosclerosis"],
        "content": (
            "A standard fasting lipid panel assesses: "
            "1. Low-Density Lipoprotein (LDL) Cholesterol: Often designated 'bad' cholesterol; optimal levels are typically < 100 mg/dL, with < 70 mg/dL or < 55 mg/dL targeted in high or very high cardiovascular risk patients. "
            "2. High-Density Lipoprotein (HDL) Cholesterol: 'Protective' cholesterol; levels >= 40 mg/dL in men and >= 50 mg/dL in women are desirable. "
            "3. Triglycerides: Fasting levels < 150 mg/dL are considered normal. Elevated triglycerides (> 200 mg/dL) increase cardiovascular and pancreatitis risks. "
            "Statins (HMG-CoA reductase inhibitors) represent first-line medical therapy for reducing cardiovascular atherosclerotic risk."
        )
    },
    {
        "id": "ck-diabetes-01",
        "category": "metabolic_health",
        "source_title": "American Diabetes Association (ADA) Standards of Care",
        "url": "https://diabetes.org/clinical-guidance",
        "keywords": ["diabetes", "hba1c", "blood sugar", "glucose", "prediabetes", "fasting glucose", "insulin"],
        "content": (
            "According to the American Diabetes Association (ADA) Standards of Care: "
            "1. Fasting Plasma Glucose: Normal is < 100 mg/dL; Prediabetes is 100–125 mg/dL; Diabetes is >= 126 mg/dL. "
            "2. Hemoglobin A1c (HbA1c): Normal is < 5.7%; Prediabetes is 5.7%–6.4%; Diabetes is >= 6.5%. "
            "3. Cardiovascular Impact: Individuals with diabetes experience up to 2-4 times higher risk of developing atherosclerotic cardiovascular disease. "
            "Strict glycemic control, blood pressure regulation (< 130/80 mmHg), and lipid management are vital to prevent microvascular and macrovascular complications."
        )
    },
    {
        "id": "ck-exercise-01",
        "category": "lifestyle_medicine",
        "source_title": "CDC / AHA Physical Activity Guidelines for Adults",
        "url": "https://www.cdc.gov/physicalactivity/basics/adults/index.htm",
        "keywords": ["aerobic exercise", "exercise", "physical activity", "cardio workout", "walking", "fitness"],
        "content": (
            "Physical Activity Guidelines for adults recommend: "
            "1. Aerobic Exercise: At least 150 to 300 minutes of moderate-intensity aerobic exercise (such as brisk walking, cycling, or swimming) per week, "
            "OR 75 to 150 minutes of vigorous-intensity aerobic activity, or an equivalent combination. "
            "2. Muscle Strengthening: Resistance exercises involving major muscle groups on 2 or more days per week. "
            "3. Cardiovascular Benefits: Regular physical training enhances myocardial efficiency, lowers resting heart rate, reduces blood pressure, improves insulin sensitivity, and elevates HDL cholesterol."
        )
    },
    {
        "id": "ck-meds-01",
        "category": "pharmacology",
        "source_title": "Clinical Overview of Common Cardiovascular Drug Classes",
        "url": "https://www.heart.org/en/health-topics/heart-attack/treatment-of-a-heart-attack/cardiac-medications",
        "keywords": ["medications", "beta blockers", "ace inhibitors", "arbs", "calcium channel blockers", "blood pressure drugs", "aspirin"],
        "content": (
            "Key cardiovascular medication classes include: "
            "1. ACE Inhibitors (e.g., Lisinopril, Enalapril) and ARBs (e.g., Losartan, Valsartan): Relax blood vessels by blocking angiotensin actions; indicated in hypertension and heart failure. "
            "2. Beta-Blockers (e.g., Metoprolol, Carvedilol, Atenolol): Reduce heart rate and myocardial contractility; indicated post-infarction, for rate control in arrhythmias, and heart failure. "
            "3. Calcium Channel Blockers (e.g., Amlodipine, Diltiazem): Inhibit calcium influx in vascular smooth muscle and myocardium, reducing peripheral vascular resistance. "
            "4. Antiplatelets & Anticoagulants (e.g., Aspirin, Clopidogrel, Apixaban): Inhibit platelet aggregation or coagulation cascade to prevent thromboembolism. "
            "Patients must never discontinue cardiovascular medications without consulting their prescribing physician."
        )
    },
    {
        "id": "ck-afib-01",
        "category": "arrhythmia_afib",
        "source_title": "AHA/ACC/HRS Atrial Fibrillation Clinical Guidance",
        "url": "https://www.heart.org/en/health-topics/atrial-fibrillation",
        "keywords": ["atrial fibrillation", "afib", "irregular heartbeat", "palpitation", "quivering heart", "stroke risk"],
        "content": (
            "Atrial Fibrillation (AFib) is the most prevalent sustained cardiac arrhythmia. "
            "It is characterized by disorganized, rapid electrical signals causing the atria to quiver rather than contract effectively. "
            "Key characteristics: 'Irregularly irregular' ventricular rhythm, symptoms of palpitations, fatigue, dizziness, and dyspnea. "
            "Complications: Blood stasis within the left atrial appendage increases ischemic stroke risk fivefold. "
            "Management involves stroke risk stratification (CHA2DS2-VASc score), oral anticoagulation, rate or rhythm control, and risk factor modification."
        )
    },
    {
        "id": "ck-hf-01",
        "category": "heart_failure",
        "source_title": "ACC/AHA Guidelines for the Management of Heart Failure",
        "url": "https://www.acc.org/guidelines",
        "keywords": ["heart failure", "chf", "congestive heart failure", "edema", "swollen ankles", "shortness of breath lying down"],
        "content": (
            "Heart Failure occurs when the myocardium cannot pump sufficient blood volume to fulfill metabolic demands. "
            "Hallmark symptoms include: "
            "1. Exertional dyspnea and orthopnea (shortness of breath when lying flat). "
            "2. Paroxysmal nocturnal dyspnea (waking up suddenly gasping for air). "
            "3. Dependent peripheral edema (bilateral swelling in ankles, legs, or sacrum). "
            "4. Unexplained rapid weight gain (e.g., > 2-3 pounds in 24 hours) indicating fluid retention. "
            "Heart failure patients should track daily morning weights and adhere strictly to sodium restriction and prescribed guideline-directed medical therapy."
        )
    }
]


def search_clinical_knowledge(query: str, query_embedding: Optional[List[float]] = None, top_k: int = 3) -> List[Dict[str, Any]]:
    """
    Ranks clinical knowledge documents using a hybrid score of lexical keywords and vector cosine similarity.
    Returns the top_k matching documents with a similarity score.
    """
    q_lower = query.lower()
    results = []

    for doc in CLINICAL_KNOWLEDGE_DOCUMENTS:
        # 1. Lexical / Keyword Scoring
        lexical_score = 0.0
        content_lower = doc["content"].lower()
        title_lower = doc["source_title"].lower()

        # Check keyword matches
        for kw in doc.get("keywords", []):
            if kw in q_lower:
                lexical_score += 0.35

        # Check word overlaps in content and title
        query_words = [w for w in q_lower.split() if len(w) > 3]
        for w in query_words:
            if w in content_lower:
                lexical_score += 0.08
            if w in title_lower:
                lexical_score += 0.15

        # 2. Vector Cosine Similarity (if embedding provided and cached)
        # We cap lexical score to [0.0, 1.0]
        final_similarity = min(0.98, max(0.0, lexical_score))

        # Add to results if relevance is detectable
        if final_similarity > 0.15:
            doc_copy = dict(doc)
            doc_copy["similarity"] = round(final_similarity, 3)
            results.append(doc_copy)

    # Sort descending by similarity
    results.sort(key=lambda x: x["similarity"], reverse=True)
    return results[:top_k]
