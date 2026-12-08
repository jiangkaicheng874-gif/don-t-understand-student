# 教师端 Web V0.4

教师端的 Flutter 入口为 `mobile/lib/teacher_main.dart`。登录复用 Flask 账号、Bearer 会话和现有主题。教师数据的读取及写入由 Flask 按角色和资源归属鉴权。

## 本地联调

在后端终端从仓库根目录运行以下命令。演示数据会写入独立的本地测试库。

```sh
cd backend
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
export APP_DB="$PWD/instance/teacher-web-dev.sqlite3"
export APP_CORS_ORIGINS=http://127.0.0.1:7357
.venv/bin/python -m flask --app app seed-demo
.venv/bin/python -m flask --app app run --host 127.0.0.1 --port 8000
```

从另一终端运行前端并在浏览器打开 `http://127.0.0.1:7357`。

```sh
cd mobile
flutter pub get
flutter run -d web-server --web-hostname 127.0.0.1 --web-port 7357 \
  --target lib/teacher_main.dart \
  --dart-define=TEACHING_API_BASE_URL=http://127.0.0.1:8000/api/v1
```

本地演示教师为 `demo_teacher`，学生为 `demo_student`，两者密码均为 `Demo123456`。生产环境使用实际教师账号。

## 构建和部署

```sh
cd mobile
flutter build web --release --no-web-resources-cdn --target lib/teacher_main.dart
```

发布 `mobile/build/web` 到静态站点。默认同源访问 `/api/v1`，由站点反向代理至 Flask。API 独立域名时，构建附加 `--dart-define=TEACHING_API_BASE_URL=https://教学服务域名/api/v1`，并在 Flask 配置 `APP_CORS_ORIGINS` 为教师站点的 HTTPS 来源。部署在子目录时附加 `--base-href /教师站点目录/`。

教师端随构建打包一份常用汉字字体，供浏览器缺少相应字形时回退使用。字体源为 Noto Sans SC，许可证随仓库与构建包分发。 [字体来源](https://fonts.google.com/noto/specimen/Noto+Sans+SC)

## 后端支持范围

- 作业经 `POST /assignments` 发布，后测由 `PUT /assignments/{id}/quiz/questions` 保存。若发布成功、题库保存失败，页面保留作业编号，可重试题库保存。发布请求超时且结果不明时，可先回作业列表刷新。
- 学情完成率按已完成学习人次除以应完成人次。后测汇总沿用后端按题量加权的口径。实验组时间仅统计已完成学习的学生。
- 教师可配置作业关联实验，使用两个现有学习组。普通学习组及反向教学组采用后端提供的共同后测。
- 认知前测、单题知识点或维度、教师读取完整讲题记录、知识点掌握及误区数据、作业编辑删除、独立实验实体等由后端后续提供。页面在对应区域展示待接入状态。
- 请求和响应协议见 [第一周接口](../backend/API.md) 与 [第二周接口](../backend/WEEK2_API.md)。
