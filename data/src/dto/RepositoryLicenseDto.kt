package moe.yumeyuka.yumehub.data.api.dto

import kotlinx.serialization.Serializable

/** 许可证接口只需文件名定位，正文由文件页按 ref/path 读取。 */
@Serializable data class RepositoryLicenseDto(val path: String? = null)
