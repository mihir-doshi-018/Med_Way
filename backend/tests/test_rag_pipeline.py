"""
Unit Tests for Clinical RAG Intent Classification and Grounded Responses.
"""

import pytest
from backend.services.clinical_knowledge import search_clinical_knowledge
from backend.services.llm_service import llm_service


@pytest.mark.asyncio
async def test_intent_classification():
    assert await llm_service.classify_intent("Generate my weekly PDF report") == "report"
    assert await llm_service.classify_intent("What is tachycardia?") == "clinical_rag"
    assert await llm_service.classify_intent("What are normal blood pressure ranges?") == "clinical_rag"


@pytest.mark.asyncio
async def test_emergency_guidance_screening():
    response = await llm_service.generate_grounded_clinical_response(
        user_prompt="I am feeling crushing chest pain and shortness of breath"
    )
    assert "EMERGENCY NOTICE" in response
    assert "911" in response


@pytest.mark.asyncio
async def test_clinical_knowledge_retrieval():
    bp_results = search_clinical_knowledge("What are normal blood pressure ranges?")
    assert len(bp_results) > 0
    assert "blood pressure" in bp_results[0]["source_title"].lower() or "hypertension" in bp_results[0]["source_title"].lower()

    hr_results = search_clinical_knowledge("What is a normal resting heart rate?")
    assert len(hr_results) > 0
    assert "heart rate" in hr_results[0]["source_title"].lower() or "pulse" in hr_results[0]["source_title"].lower()


@pytest.mark.asyncio
async def test_unfound_clinical_knowledge_response():
    response = await llm_service.generate_grounded_clinical_response(
        user_prompt="What is the speed of light in vacuum?",
        retrieved_knowledge=[]
    )
    assert "I do not have" in response or "clinical knowledge base" in response
    assert "telemetry" not in response.lower()
    assert "heart rate data to analyze" not in response.lower()
