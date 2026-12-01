"""Generate a circular rod from the segment lengths in params.json."""

import json
import math
from pathlib import Path

import bpy


CROSS_SECTION_RADIUS = 0.05
PROFILE_RESOLUTION = 64
ROD_COLLECTION_NAME = "Generated Rod"
ROD_OBJECT_NAME = "Rod"
NODE_GROUP_NAME = "GN_Rod_From_Lengths"
SUPPORTS_COLLECTION_NAME = "Generated Supports"
SUPPORT_ASSETS_COLLECTION_NAME = "Support Asset Sources"
SUPPORTS_OBJECT_NAME = "Supports"
SUPPORTS_NODE_GROUP_NAME = "GN_Supports_From_Points"
SUPPORTS_ATTRIBUTE_NAME = "support_type"
SUPPORT_ASSETS_FILE_NAME = "assets.blend"
SUPPORT_OBJECT_NAMES = {
    "base": "Base_support",
    "cone": "Cone_support",
}
SUPPORT_TYPE_IDS = {
    "base": 0,
    "cone": 1,
}
EXPORT_FILE_NAME = "rod.fbx"
GODOT_MODELS_DIRECTORY = Path("godo") / "3d-rod" / "models"
LEGACY_COLLECTION_NAMES = ("Generated Loads",)


def get_params_path():
    """Find params.json beside this script, the .blend file, or in cwd."""
    candidate_directories = []

    script_file = globals().get("__file__")
    if script_file:
        script_directory = Path(script_file).resolve().parent
        # Blender text blocks may have a pseudo-path such as
        # ``rod_generated.blend/build_rod.py``. Use it only when it exists.
        if script_directory.is_dir():
            candidate_directories.append(script_directory)

    if bpy.data.filepath:
        blend_directory = Path(bpy.data.filepath).resolve().parent
        if blend_directory.is_dir() and blend_directory not in candidate_directories:
            candidate_directories.append(blend_directory)

    current_directory = Path.cwd().resolve()
    if current_directory.is_dir() and current_directory not in candidate_directories:
        candidate_directories.append(current_directory)

    for directory in candidate_directories:
        params_path = directory / "params.json"
        if params_path.is_file():
            return params_path

    if candidate_directories:
        return candidate_directories[0] / "params.json"
    return Path.cwd() / "params.json"


def read_params(params_path):
    if not params_path.is_file():
        raise FileNotFoundError(
            "Не найден params.json рядом со скриптом, файлом .blend или в текущей "
            f"папке: {params_path}"
        )

    try:
        data = json.loads(params_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as error:
        raise ValueError(
            f"Ошибка в JSON, строка {error.lineno}, столбец {error.colno}: "
            f"{error.msg}"
        ) from error

    if not isinstance(data, dict):
        raise ValueError("Корневой элемент params.json должен быть объектом.")

    lengths = data.get("length")
    if not isinstance(lengths, list) or not lengths:
        raise ValueError('Поле "length" должно быть непустым массивом чисел.')

    checked_lengths = []
    for index, value in enumerate(lengths, start=1):
        if isinstance(value, bool) or not isinstance(value, (int, float)):
            raise ValueError(f"Длина участка №{index} должна быть числом.")
        length = float(value)
        if not math.isfinite(length) or length <= 0:
            raise ValueError(f"Длина участка №{index} должна быть конечной и больше нуля.")
        checked_lengths.append(length)

    supports = normalize_support_types(data.get("supports", []), len(checked_lengths) + 1)
    return checked_lengths, supports


def normalize_support_types(raw_supports, point_count):
    """Read one optional support type per rod point; missing entries mean no support."""
    if raw_supports is None:
        raw_supports = []
    if not isinstance(raw_supports, list):
        raise ValueError('Поле "supports" должно быть массивом типов опор.')

    checked_supports = []
    for point_index in range(point_count):
        support_type = raw_supports[point_index] if point_index < len(raw_supports) else None
        if support_type is None or support_type == "":
            checked_supports.append(None)
            continue
        if not isinstance(support_type, str):
            raise ValueError(
                f"Тип опоры в точке №{point_index + 1} должен быть строкой, null или пустым."
            )

        support_type = support_type.strip().lower()
        if support_type not in SUPPORT_OBJECT_NAMES:
            allowed_types = ", ".join(SUPPORT_OBJECT_NAMES)
            raise ValueError(
                f"Неизвестный тип опоры в точке №{point_index + 1}: {support_type!r}. "
                f"Допустимые типы: {allowed_types}."
            )
        checked_supports.append(support_type)

    return checked_supports


def remove_legacy_generated_objects():
    """Remove loads and supports made by the previous version of the script."""
    for collection_name in LEGACY_COLLECTION_NAMES:
        collection = bpy.data.collections.get(collection_name)
        if collection is None:
            continue

        for obj in list(collection.objects):
            bpy.data.objects.remove(obj, do_unlink=True)

        bpy.data.collections.remove(collection, do_unlink=True)


def get_or_create_rod_collection():
    collection = bpy.data.collections.get(ROD_COLLECTION_NAME)
    if collection is None:
        collection = bpy.data.collections.new(ROD_COLLECTION_NAME)
        bpy.context.scene.collection.children.link(collection)

    # Replace only the rod previously generated in this collection.
    for obj in list(collection.objects):
        bpy.data.objects.remove(obj, do_unlink=True)

    for mesh in list(bpy.data.meshes):
        if mesh.name.startswith("GeneratedMesh_") and mesh.users == 0:
            bpy.data.meshes.remove(mesh)

    return collection


def get_or_create_supports_collection():
    collection = bpy.data.collections.get(SUPPORTS_COLLECTION_NAME)
    if collection is None:
        collection = bpy.data.collections.new(SUPPORTS_COLLECTION_NAME)
        bpy.context.scene.collection.children.link(collection)

    for obj in list(collection.objects):
        bpy.data.objects.remove(obj, do_unlink=True)

    for mesh in list(bpy.data.meshes):
        if mesh.name.startswith("GeneratedMesh_Supports") and mesh.users == 0:
            bpy.data.meshes.remove(mesh)

    return collection


def get_or_create_support_assets_collection():
    collection = bpy.data.collections.get(SUPPORT_ASSETS_COLLECTION_NAME)
    if collection is not None:
        for obj in list(collection.objects):
            bpy.data.objects.remove(obj, do_unlink=True)
        bpy.data.collections.remove(collection, do_unlink=True)

    collection = bpy.data.collections.new(SUPPORT_ASSETS_COLLECTION_NAME)
    bpy.context.scene.collection.children.link(collection)
    return collection


def load_support_assets(asset_path, support_types, collection):
    """Append only the support models used in this JSON into a source collection."""
    requested_types = list(dict.fromkeys(
        support_type for support_type in support_types if support_type is not None
    ))
    if not requested_types:
        return {}
    if not asset_path.is_file():
        raise FileNotFoundError(f"Не найден файл с моделями опор: {asset_path}")

    requested_object_names = [SUPPORT_OBJECT_NAMES[support_type] for support_type in requested_types]
    with bpy.data.libraries.load(str(asset_path), link=False) as (data_from, data_to):
        available_objects = set(data_from.objects)
        missing_objects = [
            object_name
            for object_name in requested_object_names
            if object_name not in available_objects
        ]
        if missing_objects:
            raise ValueError(
                f"В {asset_path.name} не найдены объекты: {', '.join(missing_objects)}."
            )
        data_to.objects = requested_object_names

    loaded_assets = {}
    for support_type, obj in zip(requested_types, data_to.objects):
        if obj is None:
            raise RuntimeError(
                f"Не удалось загрузить модель опоры {SUPPORT_OBJECT_NAMES[support_type]}."
            )

        # The source objects in assets.blend may be translated for preview.
        # Their mesh shape, rotation and scale are preserved; their origin is aligned to the rod point.
        obj.location = (0.0, 0.0, 0.0)
        collection.objects.link(obj)
        obj.hide_set(True)
        loaded_assets[support_type] = obj

    return loaded_assets


def make_geometry_node_group():
    old_group = bpy.data.node_groups.get(NODE_GROUP_NAME)
    if old_group is not None and old_group.users == 0:
        bpy.data.node_groups.remove(old_group)

    group = bpy.data.node_groups.new(NODE_GROUP_NAME, "GeometryNodeTree")

    if bpy.app.version >= (4, 0, 0):
        group.interface.new_socket(
            name="Geometry", in_out="INPUT", socket_type="NodeSocketGeometry"
        )
        group.interface.new_socket(
            name="Geometry", in_out="OUTPUT", socket_type="NodeSocketGeometry"
        )
    else:
        group.inputs.new("NodeSocketGeometry", "Geometry")
        group.outputs.new("NodeSocketGeometry", "Geometry")

    nodes = group.nodes
    nodes.clear()

    group_input = nodes.new("NodeGroupInput")
    group_input.location = (-620, 60)

    mesh_to_curve = nodes.new("GeometryNodeMeshToCurve")
    mesh_to_curve.location = (-380, 60)

    profile = nodes.new("GeometryNodeCurvePrimitiveCircle")
    profile.location = (-380, -180)
    if "Resolution" in profile.inputs:
        profile.inputs["Resolution"].default_value = PROFILE_RESOLUTION
    profile.inputs["Radius"].default_value = CROSS_SECTION_RADIUS

    curve_to_mesh = nodes.new("GeometryNodeCurveToMesh")
    curve_to_mesh.location = (-100, 60)
    if "Fill Caps" in curve_to_mesh.inputs:
        curve_to_mesh.inputs["Fill Caps"].default_value = True

    shade_smooth = nodes.new("GeometryNodeSetShadeSmooth")
    shade_smooth.location = (120, 60)
    if "Shade Smooth" in shade_smooth.inputs:
        shade_smooth.inputs["Shade Smooth"].default_value = True

    group_output = nodes.new("NodeGroupOutput")
    group_output.location = (360, 60)

    links = group.links
    links.new(group_input.outputs["Geometry"], mesh_to_curve.inputs["Mesh"])
    links.new(mesh_to_curve.outputs["Curve"], curve_to_mesh.inputs["Curve"])
    links.new(profile.outputs["Curve"], curve_to_mesh.inputs["Profile Curve"])
    links.new(curve_to_mesh.outputs["Mesh"], shade_smooth.inputs["Geometry"])
    links.new(shade_smooth.outputs["Geometry"], group_output.inputs["Geometry"])

    return group


def make_supports_geometry_node_group(support_assets):
    old_group = bpy.data.node_groups.get(SUPPORTS_NODE_GROUP_NAME)
    if old_group is not None and old_group.users == 0:
        bpy.data.node_groups.remove(old_group)

    group = bpy.data.node_groups.new(SUPPORTS_NODE_GROUP_NAME, "GeometryNodeTree")
    if bpy.app.version >= (4, 0, 0):
        group.interface.new_socket(
            name="Geometry", in_out="INPUT", socket_type="NodeSocketGeometry"
        )
        group.interface.new_socket(
            name="Geometry", in_out="OUTPUT", socket_type="NodeSocketGeometry"
        )
    else:
        group.inputs.new("NodeSocketGeometry", "Geometry")
        group.outputs.new("NodeSocketGeometry", "Geometry")

    nodes = group.nodes
    nodes.clear()

    group_input = nodes.new("NodeGroupInput")
    group_input.location = (-900, 80)

    named_attribute = nodes.new("GeometryNodeInputNamedAttribute")
    named_attribute.data_type = "INT"
    named_attribute.inputs["Name"].default_value = SUPPORTS_ATTRIBUTE_NAME
    named_attribute.location = (-700, -260)

    join_geometry = nodes.new("GeometryNodeJoinGeometry")
    join_geometry.location = (420, 80)

    branch_y = 260
    for branch_index, (support_type, support_id) in enumerate(SUPPORT_TYPE_IDS.items()):
        asset = support_assets.get(support_type)
        if asset is None:
            continue

        y = branch_y - branch_index * 420
        compare = nodes.new("FunctionNodeCompare")
        compare.data_type = "INT"
        compare.operation = "EQUAL"
        compare.inputs["B"].default_value = support_id
        compare.location = (-420, y - 170)

        object_info = nodes.new("GeometryNodeObjectInfo")
        object_info.transform_space = "RELATIVE"
        object_info.inputs["Object"].default_value = asset
        object_info.inputs["As Instance"].default_value = True
        object_info.location = (-420, y + 40)

        instance_on_points = nodes.new("GeometryNodeInstanceOnPoints")
        instance_on_points.location = (-100, y + 80)

        group.links.new(named_attribute.outputs["Attribute"], compare.inputs["A"])
        group.links.new(group_input.outputs["Geometry"], instance_on_points.inputs["Points"])
        group.links.new(compare.outputs["Result"], instance_on_points.inputs["Selection"])
        group.links.new(object_info.outputs["Geometry"], instance_on_points.inputs["Instance"])
        group.links.new(instance_on_points.outputs["Instances"], join_geometry.inputs["Geometry"])

    realize_instances = nodes.new("GeometryNodeRealizeInstances")
    realize_instances.location = (640, 80)

    group_output = nodes.new("NodeGroupOutput")
    group_output.location = (860, 80)

    group.links.new(join_geometry.outputs["Geometry"], realize_instances.inputs["Geometry"])
    group.links.new(realize_instances.outputs["Geometry"], group_output.inputs["Geometry"])
    return group


def build_point_positions(lengths):
    positions = [(0.0, 0.0, 0.0)]
    x_position = 0.0
    for segment_length in lengths:
        x_position += segment_length
        positions.append((x_position, 0.0, 0.0))
    return positions


def build_rod(lengths, collection):
    point_positions = build_point_positions(lengths)
    edges = [(index, index + 1) for index in range(len(lengths))]

    mesh = bpy.data.meshes.new("GeneratedMesh_Rod")
    mesh.from_pydata(point_positions, edges, [])
    mesh.update()

    rod = bpy.data.objects.new(ROD_OBJECT_NAME, mesh)
    collection.objects.link(rod)

    modifier = rod.modifiers.new("Rod Geometry", "NODES")
    modifier.node_group = make_geometry_node_group()

    total_length = sum(lengths)
    rod["segment_count"] = len(lengths)
    rod["segment_lengths_m"] = json.dumps(lengths)
    rod["total_length_m"] = total_length
    rod["cross_section"] = "circle"
    rod["cross_section_radius_m"] = CROSS_SECTION_RADIUS

    return rod, total_length, point_positions


def build_supports(point_positions, support_types, collection, support_assets):
    support_positions = []
    support_type_ids = []
    support_point_indices = []

    for point_index, support_type in enumerate(support_types):
        if support_type is None:
            continue
        support_positions.append(point_positions[point_index])
        support_type_ids.append(SUPPORT_TYPE_IDS[support_type])
        support_point_indices.append(point_index)

    if not support_positions:
        return None

    mesh = bpy.data.meshes.new("GeneratedMesh_Supports_Points")
    mesh.from_pydata(support_positions, [], [])
    mesh.update()

    support_type_attribute = mesh.attributes.new(
        name=SUPPORTS_ATTRIBUTE_NAME,
        type="INT",
        domain="POINT",
    )
    for index, support_type_id in enumerate(support_type_ids):
        support_type_attribute.data[index].value = support_type_id

    supports = bpy.data.objects.new(SUPPORTS_OBJECT_NAME, mesh)
    collection.objects.link(supports)

    modifier = supports.modifiers.new("Supports Geometry", "NODES")
    modifier.node_group = make_supports_geometry_node_group(support_assets)

    supports["support_count"] = len(support_positions)
    supports["support_types"] = json.dumps(
        [support_types[index] for index in support_point_indices]
    )
    supports["support_point_indices"] = json.dumps(support_point_indices)

    return supports


def export_rod_fbx(rod, supports, export_path):
    """Export the rod and the evaluated supports as separate FBX mesh objects."""
    export_path.parent.mkdir(parents=True, exist_ok=True)

    bpy.ops.object.select_all(action="DESELECT")
    export_objects = [rod]
    if supports is not None:
        export_objects.append(supports)
    for obj in export_objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = rod

    result = bpy.ops.export_scene.fbx(
        filepath=str(export_path),
        use_selection=True,
        object_types={"MESH"},
        use_mesh_modifiers=True,
        apply_unit_scale=True,
        axis_forward="-Z",
        axis_up="Y",
    )
    if "FINISHED" not in result:
        raise RuntimeError(f"Не удалось экспортировать FBX: {export_path}")


def main():
    params_path = get_params_path()
    lengths, support_types = read_params(params_path)

    remove_legacy_generated_objects()
    rod_collection = get_or_create_rod_collection()
    supports_collection = get_or_create_supports_collection()
    support_assets_collection = get_or_create_support_assets_collection()
    rod, total_length, point_positions = build_rod(lengths, rod_collection)
    support_assets_path = params_path.parent / SUPPORT_ASSETS_FILE_NAME
    support_assets = load_support_assets(
        support_assets_path,
        support_types,
        support_assets_collection,
    )
    supports = build_supports(
        point_positions,
        support_types,
        supports_collection,
        support_assets,
    )

    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    scene.unit_settings.length_unit = "METERS"

    export_path = params_path.parent / GODOT_MODELS_DIRECTORY / EXPORT_FILE_NAME
    export_rod_fbx(rod, supports, export_path)

    bpy.ops.object.select_all(action="DESELECT")
    rod.select_set(True)
    bpy.context.view_layer.objects.active = rod

    print(
        f"Создан стержень: участков — {len(lengths)}, "
        f"точек — {len(point_positions)}, общая длина — {total_length:g} м."
    )
    if supports is not None:
        print(f"Созданы опоры: {supports['support_count']}.")
    else:
        print("Опоры не заданы: объект Supports не создан.")
    print(f"Экспортирован FBX: {export_path}")


main()
