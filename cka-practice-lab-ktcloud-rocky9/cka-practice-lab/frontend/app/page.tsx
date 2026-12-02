"use client";
import { useEffect, useRef, useState } from "react";
import { Terminal } from "@xterm/xterm";
import { FitAddon } from "@xterm/addon-fit";
import "@xterm/xterm/css/xterm.css";

type Check = { id: string; label: string; passed: boolean; detail: string };
type Grade = { score: number; passed: number; total: number; checks: Check[]; error?: string };
const API = process.env.NEXT_PUBLIC_API_URL || "";

export default function Home() {
  const terminalRef = useRef<HTMLDivElement>(null);
  const socketRef = useRef<WebSocket | null>(null);
  const termRef = useRef<Terminal | null>(null);
  const [grade, setGrade] = useState<Grade | null>(null);
  const [grading, setGrading] = useState(false);
  const [connection, setConnection] = useState("연결 중");
  const [hintVisible, setHintVisible] = useState(false);

  useEffect(() => {
    if (!terminalRef.current) return;
    const term = new Terminal({ cursorBlink: true, fontSize: 13, fontFamily: "'Cascadia Code', Consolas, monospace", theme: { background: "#0b1220", foreground: "#e5e7eb", cursor: "#a7f3d0" } });
    const fit = new FitAddon(); term.loadAddon(fit); term.open(terminalRef.current); fit.fit();
    term.writeln("\x1b[1;32mCKA Practice Lab Terminal\x1b[0m");
    term.writeln("실제 Kubernetes 컨텍스트에 연결합니다. 로컬 개인 학습 환경에서만 사용하세요.\r\n");
    const scheme = window.location.protocol === "https:" ? "wss" : "ws";
    const ws = new WebSocket(`${scheme}://${window.location.host}/ws/terminal`);
    socketRef.current = ws; termRef.current = term;
    ws.onopen = () => { setConnection("연결됨"); ws.send(JSON.stringify({type:"resize", rows:term.rows, cols:term.cols})); term.write("\r\n\x1b[32m터미널 연결 완료\x1b[0m\r\n"); };
    ws.onmessage = (event) => term.write(event.data);
    ws.onclose = () => setConnection("연결 끊김");
    ws.onerror = () => setConnection("연결 오류");
    term.onData(data => { if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify({type:"input", data})); });
    const onResize = () => { fit.fit(); if (ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify({type:"resize", rows:term.rows, cols:term.cols})); };
    window.addEventListener("resize", onResize);
    return () => { window.removeEventListener("resize", onResize); ws.close(); term.dispose(); };
  }, []);

  async function runGrade() {
    setGrading(true); setGrade(null);
    try {
      const response = await fetch(`${API}/api/grade/pod-create-001`, { method: "POST" });
      const data = await response.json(); setGrade(data);
    } catch { setGrade({score:0, passed:0, total:0, checks:[], error:"채점 서버에 연결할 수 없습니다. 백엔드 실행 상태를 확인하세요."}); }
    finally { setGrading(false); }
  }

  return <main className="app-shell">
    <header className="topbar"><div className="brand-mark">K</div><div><strong>CKA Practice Lab</strong><span>개인 Kubernetes 실습 환경</span></div><div className="top-spacer"/><span className="cluster-pill"><i/> {connection}</span></header>
    <section className="workspace">
      <aside className="question-panel">
        <div className="panel-kicker">PRACTICE / 01</div><div className="question-meta"><span>Workloads &amp; Scheduling</span><b>초급</b></div>
        <h1>nginx Pod 생성</h1><p className="intro">default 네임스페이스에 다음 조건을 만족하는 Pod를 생성하세요.</p>
        <div className="task-card"><div className="task-title">요구사항</div><ul><li><span>Pod 이름</span><code>nginx-pod</code></li><li><span>Container Image</span><code>nginx</code></li><li><span>Namespace</span><code>default</code></li><li><span>Container Port</span><code>80</code></li><li><span>최종 상태</span><code>Running</code></li></ul></div>
        <div className="hint-area"><button className="hint-button" onClick={()=>setHintVisible(!hintVisible)}>{hintVisible ? "힌트 숨기기" : "힌트 보기"}</button>{hintVisible && <pre>kubectl run nginx-pod --image=nginx --port=80</pre>}</div>
        <div className="grading-head"><div><h2>자동 채점</h2><p>실제 클러스터 리소스를 검사합니다.</p></div><button className="grade-button" onClick={runGrade} disabled={grading}>{grading ? "검사 중…" : "채점하기"}</button></div>
        {grade && <div className="result-card"><div className="score-line"><div><span>획득 점수</span><strong>{grade.score ?? 0}<small> / 100</small></strong></div><span className={grade.score===100?"pass-tag":"partial-tag"}>{grade.passed ?? 0}/{grade.total ?? 0} 통과</span></div>{grade.error ? <p className="error-text">{grade.error}</p> : <ul className="check-list">{grade.checks?.map(c=><li key={c.id}><span className={c.passed?"check-icon ok":"check-icon"}>{c.passed?"✓":"○"}</span><div><b>{c.label}</b><small>{c.detail}</small></div></li>)}</ul>}</div>}
        <div className="panel-foot">문제 1 / 1 <span>·</span> MVP 실습 문제</div>
      </aside>
      <section className="terminal-panel"><div className="terminal-toolbar"><div className="traffic"><i/><i/><i/></div><strong>Terminal</strong><span className="terminal-context">bash · kubectl</span><button onClick={()=>termRef.current?.clear()}>화면 지우기</button></div><div className="terminal-subbar"><span>~/cka-lab</span><span>실제 클러스터 연결</span></div><div className="terminal-view" ref={terminalRef}/><div className="terminal-footer"><span><i/> WebSocket 터미널</span><span>명령어 실행 결과는 실제 클러스터에 반영됩니다.</span></div></section>
    </section>
  </main>;
}
