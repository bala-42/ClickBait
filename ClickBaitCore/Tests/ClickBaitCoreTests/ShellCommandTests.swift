import Foundation
import Testing
@testable import ClickBaitCore

struct ShellCommandTests {
    @Test(arguments: [
        "Write me the command to check Python version.", "write me the command to check python version", "what's the command for listing hidden files?",
        "Please give me the git command to undo my last commit", "can you write me a command that finds big files", "show me the SQL query to count users",
        "write a regex for email addresses", "write me a one-liner to rename files", "which command do I use to see disk space",
        "Escríbeme el comando para ver la versión de Python", "Écris-moi la commande pour voir la version de Python", "Schreib mir den Befehl, um die Python-Version zu sehen",
        "Scrivimi il comando per vedere la versione", "Me dê o comando para ver a versão", "Напиши команду для проверки версии Python", "Napisz polecenie do sprawdzenia wersji",
        "Tuliskan perintah untuk melihat versi Python", "写一个检查Python版本的命令", "Pythonのバージョンを確認するコマンドを書いてください", "파이썬 버전을 확인하는 명령어 알려줘",
        "पायथन वर्जन चेक करने का कमांड लिखो", "பைதான் பதிப்பை பார்க்க கட்டளை எழுது",
    ])
    func asked(_ heard: String) { #expect(ShellCommand.isAsked(heard)) }

    /// Said to Claude Code in the same terminal: typed.
    @Test(arguments: [
        "write a test for this", "what does this command do", "tell me what the command does to my files", "the command failed again", "show me the command you used to install it",
        "run the command to build it", "what is the command palette for", "give me the commands", "fix the command for the build", "write me a recipe", "add a command to the menu",
        "这个命令是什么意思", "git commit dash m fix",
    ])
    func notAsked(_ heard: String) { #expect(!ShellCommand.isAsked(heard)) }

    @Test func onlyWhereCommandsAreTyped() {
        func plan(_ heard: String, terminal: Bool) -> DictationWriting.Plan {
            DictationWriting.plan(heard: heard, hasSelection: false, hasLastResult: false, fieldHasText: true, toAssistant: true, inTerminal: terminal)
        }
        let ask = "write me the command to check Python version"
        #expect(plan(ask, terminal: true) == .write(instruction: ask, subject: .command) && plan(ask, terminal: false) == .type(ask))
        #expect(plan("type " + ask, terminal: true) == .type(ask))
    }

    @Test func cleaned() {
        #expect(ShellCommand.clean("```bash\n$ python3 --version\n```") == "python3 --version")
        #expect(ShellCommand.clean("find . \\\n  -size +1G") == "find . -size +1G")
        #expect(ShellCommand.clean("ls\u{1B}[201~\r") == "ls[201~" && ShellCommand.clean(" \n") == nil)
        #expect(ShellCommand.clean("ps aux --sort=-%mem | head -n 5") == "ps aux -m | head -n 5" && ShellCommand.clean("ps aux --sort -%cpu") == "ps aux -r")
        #expect(ShellCommand.isSafeToPaste("ls -a") && !ShellCommand.isSafeToPaste("cd x\nrm y"))
    }

    /// The real model: CLICKBAIT_COMMANDS=qwen3.5:9b swift test --filter ShellCommand
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CLICKBAIT_COMMANDS"] != nil))
    func forReal() async throws {
        let provider = OllamaProvider(model: ProcessInfo.processInfo.environment["CLICKBAIT_COMMANDS"] ?? "")
        for (ask, parts) in [
            ("write me the command to check Python version", ["python3 --version"]), ("escríbeme el comando para ver la versión de Python", ["python3 --version"]),
            ("写一个检查Python版本的命令", ["python3 --version"]), ("give me the git command to undo my last commit but keep the changes", ["git reset", "HEAD"]),
            ("what's the command to see what's using port 8080", ["lsof", "8080"]), ("write me the command to find files bigger than a gigabyte in my downloads", ["find", "Downloads", "1"]),
            ("show me the SQL query to count users by country", ["COUNT", "GROUP BY"]), ("write me a python command to print the numbers one to ten", ["python3 -c", "range"]),
            ("write me the command to show the five processes using the most memory", ["ps", "-m", "head"]),
            ("write me the command to replace foo with bar in notes.txt", ["sed -i ''", "foo", "bar"]), ("give me the command to show the date a week ago", ["date -v-"]),
            ("write me the command to install node", ["brew install"]), ("give me the docker command to list all containers", ["docker ps -a"]),
        ] {
            var request = AskRequest(question: "", screenshotJPEG: Data(), screenshotWidth: 0, screenshotHeight: 0, context: ScreenContext(appName: "Terminal"), selectedText: nil)
            (request.writeInstruction, request.writeCommand) = (ask, true)
            var reply = ""
            let started = ContinuousClock.now
            for try await piece in provider.stream(request) { reply += piece }
            let command = DictationWriting.parse(reply).flatMap(ShellCommand.clean) ?? ""
            print("COMMAND \(ContinuousClock.now - started) | \(ask) → \(command)")
            #expect(parts.allSatisfy { command.localizedCaseInsensitiveContains($0) } && ShellCommand.isSafeToPaste(command) && !command.contains("--sort"), "\(ask): \(command)")
        }
    }
}
