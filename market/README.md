# 用 Gitee 发布这个插件（不需要 npm / GitHub）

DSH 的插件索引支持 **git 源**：索引里的 `source` 写成
`{"type":"git","url":"https://gitee.com/<你>/dsh-screen-answer","commit":"<40 位 commit>"}`，
DSH 安装时会执行 `git+<url>.git#<commit>` 拉取仓库，并把仓库里的 `package.json` 当作插件包。
索引 JSON 本身放在任意 https 静态主机上即可（Gitee Pages、Release 附件、对象存储都行）。

## 步骤

1. **在 Gitee 建一个公开仓库**（必须匿名可 clone，否则装的人要登录）：
   `https://gitee.com/<你的用户名>/dsh-screen-answer`

2. **把插件包推上去**（在本机 `E:\DSharnsee\dsh-screen-answer` 里执行）：

   ```powershell
   cd E:\DSharnsee\dsh-screen-answer
   git init
   git add .
   git commit -m "dsh-screen-answer 0.1.0"
   git remote add origin https://gitee.com/<你的用户名>/dsh-screen-answer.git
   git push -u origin master
   ```

3. **记下这次提交的完整 SHA**（40 位）：

   ```powershell
   git rev-parse HEAD
   ```

4. **生成索引**（把 URL 和 SHA 填进去）：

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\market\make-index.ps1 `
     -GiteeUrl https://gitee.com/<你的用户名>/dsh-screen-answer `
     -Commit <40位SHA>
   ```

5. **让索引可访问**（二选一）：
   - 开启该仓库的 **Gitee Pages**（仓库 → 服务 → Gitee Pages → 分支 `master`、保持根目录部署），
     索引 URL 形如 `https://fengmingdian.gitee.io/dsh-screen-answer/market/index.json`；
   - 或把 `market/index.json` + `market/icons/` 放到任意 https 静态站（对象存储、Cloudflare Pages 等）。
   - 要求：URL 用 `https:`、返回 2xx、不重定向；索引 ≤128 MiB。
   - ⚠️ 已实测：Gitee 的 `/raw/...` 链接会 **302 跳转**到 CDN，DSH 会拒绝，**不能**直接当索引源。

6. **在 DSH 里装**：设置 → 插件 → 实验性插件 → **自定义插件索引**（打开）→ **发现** →
   **添加索引源** → 填上面的索引 URL → 找到「截图答题控件」→ 安装（确认框里的来源应是
   git 仓库 + commit，而不是 npm）。

## 注意

- 索引里的 `url` 必须 `https://`；`commit` 必须是完整 40 位 SHA（不能写分支名）。
- 仓库不能是私有的，否则 DSH 安装会因无凭证失败。
- 改了代码要重新 commit → 用新 SHA 重新生成索引（否则客户端还装旧的）。
- npm 解封后仍建议补发 npm 版本：社区索引（dsh-plugin-catalog）以 npm 包为主，git 源也能用但用户需要能访问 Gitee。
