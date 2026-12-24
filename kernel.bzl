# SPDX-License-Identifier: GPL-2.0

load("@rules_pkg//pkg:install.bzl", "pkg_install")
load("@rules_pkg//pkg:mappings.bzl", "pkg_files", "strip_prefix")
load("//build/kernel/kleaf:hermetic_tools.bzl", "hermetic_genrule")
load(
    "//build/kernel/kleaf:kernel.bzl",
    "ddk_uapi_headers",
    "kernel_abi",
    "kernel_module_group",
    "kernel_modules_install",
)
load("//system/tools/dtbtool:merge_dtbs.bzl", "target_merged_dtb")

def target_kernel_modules(tv, kernel_path, module_path, modules):
    """External modules, their install and ABI targets."""
    kernel_module_group(
        name = "{}_external_modules".format(tv),
        srcs = [m.replace("%p", module_path).replace("%b", tv) for m in modules],
    )

    kernel_modules_install(
        name = "{}_modules_install".format(tv),
        kernel_build = "{}:{}".format(kernel_path, tv),
        kernel_modules = [
            ":{}_external_modules".format(tv),
        ],
    )

    kernel_abi(
        name = "{}_abi".format(tv),
        kernel_build = "{}:{}".format(kernel_path, tv),
        kernel_modules = [
            ":{}_external_modules".format(tv),
        ],
        module_grouping = False,
    )

def target_kernel_uapi_headers(tv, kernel_path, module_path, headers):
    """Kernel and DDK module uapi headers merged into kernel-uapi-headers.tar.gz."""
    kernel_build = "{}:{}".format(kernel_path, tv)

    ddk_uapi_headers(
        name = "{}_ddk_uapi_headers".format(tv),
        srcs = [h.replace("%p", module_path) for h in headers],
        out = "{}/ddk-uapi-headers.tar.gz".format(tv),
        kernel_build = kernel_build,
    )

    hermetic_genrule(
        name = "{}_merged_kernel_uapi_headers".format(tv),
        srcs = [
            "{}_uapi_headers".format(kernel_build),
            ":{}_ddk_uapi_headers".format(tv),
        ],
        outs = [
            "{}/kernel-uapi-headers.tar.gz".format(tv),
        ],
        cmd = """
            mkdir -p out
            tar -xzf $$(find bazel-out/ -name kernel-uapi-headers.tar.gz -print -quit) -C out
            tar -xzf $$(find bazel-out/ -name ddk-uapi-headers.tar.gz -print -quit) -C out
            tar -czf $(@D)/kernel-uapi-headers.tar.gz -C out .
        """,
    )

    pkg_files(
        name = "{}_uapi_headers_dist_files".format(tv),
        srcs = [
            ":{}_merged_kernel_uapi_headers".format(tv),
        ],
        strip_prefix = strip_prefix.files_only(),
    )

    pkg_install(
        name = "{}_uapi_headers_dist".format(tv),
        srcs = [":{}_uapi_headers_dist_files".format(tv)],
        destdir = "out/{}/dist".format(tv),
    )

def target_kernel_dist(tv, kernel_path, packages):
    """<tv>_dist: everything kernel.mk takes from the kernel platform build."""
    pkg_files(
        name = "{}_dist_files".format(tv),
        srcs = packages + [
            # Mixed build: Additional GKI artifacts.
            "{}:kernel_aarch64".format(kernel_path),
            "{}:kernel_aarch64_modules".format(kernel_path),
            "{}:kernel_aarch64_images_system_dlkm_image".format(kernel_path),
        ],
        strip_prefix = strip_prefix.files_only(),
    )

    pkg_install(
        name = "{}_dist".format(tv),
        srcs = [":{}_dist_files".format(tv)],
        destdir = "out/{}/dist".format(tv),
    )

def target_kernel_package(
    msm_target,
    variant,
    headers = [],
    modules = [],
    kernel_path = "//vendor/qcom/kernel",
    module_path = "//vendor/qcom/sm8450-modules",
    dtbo_image = True,
    dtbo_page_size = 4096,
):
    """Kernel dist package for <msm_target>_<variant>.

    Args:
      msm_target: e.g. "parrot".
      variant: e.g. "perf".
      headers: uapi header labels, "%p" is replaced with module_path.
      modules: external module labels, "%p" is replaced with module_path and
        "%b" with <msm_target>_<variant>.
      kernel_path: package of the kernel_build.
      module_path: root of the external modules.
      dtbo_image: whether to build the merged dtb.img and dtbo.img.
      dtbo_page_size: page size for dtbo.img.
    """
    tv = "{}_{}".format(msm_target, variant)
    kernel_build = "{}:{}".format(kernel_path, tv)

    packages = [kernel_build]
    if modules:
        target_kernel_modules(tv, kernel_path, module_path, modules)
        packages.append(":{}_modules_install".format(tv))
    if headers:
        target_kernel_uapi_headers(tv, kernel_path, module_path, headers)
        packages.append(":{}_merged_kernel_uapi_headers".format(tv))
    if dtbo_image:
        target_merged_dtb(tv, kernel_build, page_size = dtbo_page_size)
        packages.append(":{}_merged_dtb".format(tv))
    target_kernel_dist(tv, kernel_path, packages)
