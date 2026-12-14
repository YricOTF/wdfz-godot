class_name OfficeRecord
extends RefCounted
## Shared campus state. All interaction is local to the fictional simulation.
const DOORS := ["admin2:21:16"]
const CARDS := [
	["HTTP 中通常用于读取资源的方法是哪一个？","GET","DELETE","PATCH"],
	["HTTP 403 通常表示什么？","服务器理解请求但拒绝执行","页面已永久移动","响应成功"],
	["HTTP 404 表示什么？","未找到所请求的资源","需要付款","网关超时"],
	["以下哪项有助于保护会话 Cookie？","设置 HttpOnly，减少脚本读取风险","把它写进网址","在公开页面展示它"],
	["退出登录后，服务器应怎样处理旧会话？","使旧会话失效","只改变按钮颜色","无限延长会话"],
	["数据库查询怎样避免把输入误当作 SQL 指令？","使用参数化查询","只检查文本长度","只改页面颜色"],
	["在 HTML 文本节点显示用户留言时，怎样防范 XSS？","按输出上下文转义","直接拼成 HTML","隐藏输入框"],
	["怎样安全地保存上传文件？","验证内容并存放在不可执行的位置","只看文件名","一律允许执行"],
	["HTML 中用来标记超链接的元素是什么？","a","title","meta"],
	["URL 中的 %20 通常代表什么字符？","空格","加号","百分号"],
	["Base64 能否替代加密保护隐私？","不能，它是可逆的编码","能，它需要密钥","能，它不可逆"],
	["身份验证主要回答什么问题？","访问者是谁","允许读取哪些记录","文件有多大"],
	["学校系统应在何处检查学生能否读取某份个人档案？","服务器在每次请求时","只在浏览器首页","只在首次安装时"]
]


static func fresh() -> Dictionary:
	return {"day":0, "today":0, "total":0, "rolled":0, "open":false, "note":false, "card":-1, "slot":-1}


static func valid(s: Variant) -> bool:
	if not s is Dictionary or not s.get("open") is bool or not s.get("note") is bool: return false
	if not SaveSchema.is_integer(s.get("day"),0,100000) or not SaveSchema.is_integer(s.get("today"),0,2): return false
	if not SaveSchema.is_integer(s.get("rolled"),0,int(s.day)) or not SaveSchema.is_integer(s.get("total"),int(s.today),int(s.day)*2): return false
	if (s.open and (s.rolled==0 or s.total<3)) or (s.note and not s.open): return false
	return SaveSchema.is_integer(s.get("card"),-1,CARDS.size()-1) and SaveSchema.is_integer(s.get("slot"),-1,2) \
		and ((s.card == -1 and s.slot == -1) or (s.note and s.card>=0 and s.slot>=0))


static func advance(s: Dictionary, day: int, run_seed: String, knock: bool) -> String:
	if s.open or day < int(s.day) or day < 1: return ""
	if day > int(s.day):
		s.day = day
		s.today = 0
	if knock:
		if int(s.today)>=2: return "我：今天已经敲过两次了。"
		s.today = int(s.today)+1
		s.total = int(s.total)+1
	if int(s.total)>=3 and int(s.rolled)<day:
		s.rolled = day
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([run_seed,day,"office"])
		s.open = rng.randf()<.85
		if s.open: return "广播：请刚才敲门的同学到学工处来一趟。"
	return "我敲了敲门。里面没有回应。" if knock else ""


static func question(s: Dictionary, run_seed: String) -> Dictionary:
	if not s.note: return {}
	if int(s.card)<0:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([run_seed,"desk",int(s.rolled)])
		s.card = rng.randi_range(0,CARDS.size()-1)
		s.slot = rng.randi_range(0,2)
	var row: Array = CARDS[int(s.card)]
	var labels := row.slice(2)
	labels.insert(int(s.slot),row[1])
	return {"text":"校园主机 · SSH 模拟接入\n" + row[0], "labels":labels}


static func accept(s: Dictionary, answer: int) -> bool:
	return s.note and int(s.card)>=0 and answer>=0 and int(s.slot)==answer
