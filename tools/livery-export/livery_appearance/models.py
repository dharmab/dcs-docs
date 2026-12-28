"""Read names from EDM model files."""

import os
import re
from collections.abc import Iterable
from concurrent.futures import ThreadPoolExecutor

from .install import FileRef, model_key
from .liveries import Livery, TextureIndex, is_body_texture


def _find_model(names: Iterable[str], models: dict[str, list[str]]) -> str | None:
    """The unit's model, or else the shortest model name that starts the same way."""
    keys = [model_key(name) for name in names]
    exact = next((key for key in keys if key in models), None)
    similar = (
        min((m for m in models if m.startswith(key)), key=len, default=None)
        for key in keys
    )
    found = exact or next((key for key in similar if key), None)
    return min(models[found]) if found else None


def built_in_textures(
    names: Iterable[str], models: dict[str, list[str]], index: TextureIndex
) -> list[FileRef]:
    """Body textures that the model with one of these names uses by itself."""
    name_pattern = re.compile(rb"[\w\-+ .#()]{4,80}")
    # Texture names are near the start of a model
    names_size = 6_000_000
    not_paint = re.compile(
        r".*(_nm|_nrm|_normal|_norm|_n|_spec|_specul|_specular|roughmet|_d_in|_s|fonar"
        r"|_dam|_spc|_label|_decol|_roughness|znak|krug|emblem|zashivka|\+flag|k36|others)"
        r"|(sopla|kabina|flame).*|.*(wint|damag|dmg|detail|holes|holles|forsag|nomera|eject|pilot"
        r"|afterburn|head|boot|vn_konus).*|usaf|marines|black_all|shlem|lamp|cup|fag|setka_wz|m4\.ou|3m9m|ka-50"
        r"|.*hose\d*|has_shelter_nm",
        re.IGNORECASE,
    )
    path = _find_model(names, models)
    if path is None:
        return []
    with open(path, "rb") as file:
        data = file.read(names_size)
    found = []
    for raw in dict.fromkeys(name_pattern.findall(data)):
        name = os.path.splitext(raw.decode("latin1").strip())[0]
        if is_body_texture(name) and not not_paint.fullmatch(name):
            found.append(index.shared(name))
    return list(dict.fromkeys(ref for ref in found if ref))


def _missing_in_folder(
    liveries: list[Livery], paths: list[str]
) -> set[tuple[str, str]]:
    # The largest files with a unit's name are its detailed models
    model_count = 3
    detail = re.compile("glass|number|damage", re.IGNORECASE)
    largest = sorted(paths, key=os.path.getsize)[-model_count:]
    data = []
    for path in largest:
        with open(path, "rb") as file:
            data.append(file.read().lower())
    matched = False
    missing = set()
    for livery in liveries:
        materials = {
            use.material.lower().encode()
            for use in livery.uses
            if use.is_body and not detail.search(use.material)
        }
        if any(material in content for material in materials for content in data):
            matched = True
        elif materials:
            missing.add(livery.key)
    # If no livery matches, the file is probably not the unit's model
    return missing if matched else set()


def liveries_without_materials(
    folders: dict[str, list[Livery]], models: dict[str, list[str]]
) -> set[tuple[str, str]]:
    """Keys of the liveries whose materials are all missing from the unit's model."""
    threads = 6
    jobs = [
        (liveries, models[model_key(folder)])
        for folder, liveries in folders.items()
        if model_key(folder) in models
    ]
    with ThreadPoolExecutor(threads) as pool:
        results = pool.map(lambda job: _missing_in_folder(*job), jobs)
        return set().union(*results)
