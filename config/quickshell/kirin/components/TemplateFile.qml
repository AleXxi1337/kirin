import QtQuick
import Quickshell
import Quickshell.Io

// A config file made from a template (templates/<name> in kirin's config):
// each {{ key }} in it replaced with values[key] (keys with dots are fine:
// "color.primary"); a key it doesn't have is left as it is. Written when
// the values or the template change (editing a template shows at once),
// and only if the text is new; `written` after.
Scope {
    id: root

    // The template's file name in templates/.
    required property string template
    // Where the result goes.
    required property string output
    // { key: value }; the file isn't written while it's empty.
    property var values: ({})

    signal written

    readonly property string text: source.loaded ? render(source.content, values) : ""

    function render(template: string, values: var): string {
        return template.replace(/\{\{\s*([\w.-]+)\s*\}\}/g, (match, key) => key in values ? String(values[key]) : match);
    }

    onTextChanged: settle.restart()

    // Values often change several at once (a new scheme): written once.
    Timer {
        id: settle

        interval: 100
        onTriggered: {
            if (!source.loaded || !Object.keys(root.values).length || root.text === root.last)
                return;
            root.last = root.text;
            result.setText(root.text);
            root.written();
        }
    }

    property string last: ""

    FileView {
        id: source

        property bool loaded: false
        property string content: ""

        path: `${Quickshell.shellDir}/templates/${root.template}`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            content = text();
            loaded = true;
        }
        onLoadFailed: console.warn(`kirin: no template ${root.template}`)
    }

    FileView {
        id: result

        path: root.output
        printErrors: false
    }
}
