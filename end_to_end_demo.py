"""Compatibility entrypoint for the reading analysis API."""

from scripts.end_to_end_demo import app


if __name__ == "__main__":
    import uvicorn

    uvicorn.run(
        "scripts.end_to_end_demo:app",
        host="0.0.0.0",
        port=8000,
        reload=False,
    )
