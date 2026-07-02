# 第三方组件与致谢 / Third-party notices

## Godot Engine

本项目使用 [Godot Engine](https://godotengine.org) 4.7 运行（标准版，便携使用，不修改引擎本体）。
引擎二进制不包含在本仓库中——由 `setup_engine.bat` 从官方 GitHub Release 下载（含 SHA-512 校验），
或随 Releases 页的懒人包一起分发。

Godot Engine is distributed under the MIT license:

> Copyright (c) 2014-present Godot Engine contributors.
> Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur.
>
> Permission is hereby granted, free of charge, to any person obtaining a copy of this software
> and associated documentation files (the "Software"), to deal in the Software without
> restriction, including without limitation the rights to use, copy, modify, merge, publish,
> distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the
> Software is furnished to do so, subject to the following conditions:
>
> The above copyright notice and this permission notice shall be included in all copies or
> substantial portions of the Software.
>
> THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING
> BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
> NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
> DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
> FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

完整的引擎第三方声明见 Godot 官方仓库的 `COPYRIGHT.txt`。

## 靶体参数校准来源

各模式的靶子角度大小参照了 KovaaK's 社区场景配置的公开数据
（[fvolpe83/Scenarios](https://github.com/fvolpe83/Scenarios) 场景文件 dump 中的
`1wall 6targets` 系列参数）。本项目不包含上述任何文件，仅使用其中的尺寸数值做设计校准。

## 其余

本项目零外部资源：音效为代码合成、UI 与图标为程序化生成、字体使用系统回退。
