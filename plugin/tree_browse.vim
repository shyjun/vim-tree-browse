
" vim-tree-browse
" Interactive browser for Linux tree command output.

if exists('g:loaded_tree_browse')
    finish
endif
let g:loaded_tree_browse = 1

" ------------------------------------------------------------
" Configuration
" ------------------------------------------------------------

let g:tree_browse_initial_foldlevel = get(
            \ g:, 'tree_browse_initial_foldlevel', 99)

" ------------------------------------------------------------
" Parse tree output
" ------------------------------------------------------------

function! s:ParseTree(lines) abort
    let l:nodes = []
    let l:summary = ''

    let l:branch_pattern =
                \ '\%u251c\%u2500\%u2500 \|\%u2514\%u2500\%u2500 '

    let l:branch_len = strlen(
                \ nr2char(0x251c) . nr2char(0x2500)
                \ . nr2char(0x2500) . ' ')

    for l:text in a:lines

        " Detect the standard tree summary.
        if l:text =~# '^\s*\d\+\s\+director'
            let l:summary = l:text
            break
        endif

        if empty(l:text)
            continue
        endif

        let l:branch_pos = match(l:text, l:branch_pattern)

        if l:branch_pos >= 0
            let l:indent = strpart(l:text, 0, l:branch_pos)
            let l:prefix = strpart(
                        \ l:text, 0, l:branch_pos + l:branch_len)
            let l:name = strpart(
                        \ l:text, l:branch_pos + l:branch_len)

            " Each tree indentation level occupies four characters.
            let l:depth = strchars(l:indent) / 4 + 1

        elseif empty(l:nodes)
            " First line is the root directory.
            let l:prefix = ''
            let l:name = l:text
            let l:depth = 0

        else
            " Ignore unexpected non-tree lines.
            continue
        endif

        call add(l:nodes, {
                    \ 'prefix': l:prefix,
                    \ 'name': l:name,
                    \ 'depth': l:depth
                    \ })
    endfor

    if empty(l:nodes)
        return {}
    endif

    " Determine directories and descendant ranges.
    for l:i in range(0, len(l:nodes) - 1)

        let l:node = l:nodes[l:i]

        let l:next_depth = l:i + 1 < len(l:nodes)
                    \ ? l:nodes[l:i + 1].depth : -1

        let l:node.is_dir = l:next_depth > l:node.depth
                    \ || l:node.name =~# '/$'

        let l:node.has_fold = l:next_depth > l:node.depth
        let l:node.end_index = l:i

        if l:node.has_fold
            let l:j = l:i + 1

            while l:j < len(l:nodes)
                        \ && l:nodes[l:j].depth > l:node.depth
                let l:node.end_index = l:j
                let l:j += 1
            endwhile
        endif
    endfor

    return {
                \ 'nodes': l:nodes,
                \ 'summary': l:summary
                \ }
endfunction

" ------------------------------------------------------------
" Current node
" ------------------------------------------------------------

function! s:CurrentNode() abort
    let l:index = get(
                \ b:tb_line_to_node, string(line('.')), -1)

    if l:index < 0
        return {}
    endif

    return b:tb_nodes[l:index]
endfunction

" ------------------------------------------------------------
" Navigation
" ------------------------------------------------------------

function! s:Toggle() abort
    let l:node = s:CurrentNode()

    if empty(l:node) || !l:node.has_fold
        return
    endif

    normal! za
endfunction

function! s:Right() abort
    let l:node = s:CurrentNode()

    if empty(l:node) || !l:node.has_fold
        return
    endif

    if foldclosed(line('.')) != -1
        normal! zo
    elseif line('.') < l:node.end_line
        call cursor(line('.') + 1, 1)
    endif
endfunction

function! s:Left() abort
    let l:node = s:CurrentNode()

    if empty(l:node)
        return
    endif

    " Collapse an expanded directory.
    if l:node.has_fold && foldclosed(line('.')) == -1
        normal! zc
        return
    endif

    " Otherwise move to the nearest parent.
    if l:node.depth <= 0
        return
    endif

    for l:i in reverse(range(0, len(b:tb_nodes) - 1))
        let l:parent = b:tb_nodes[l:i]

        if l:parent.line < line('.')
                    \ && l:parent.depth < l:node.depth
            call cursor(l:parent.line, 1)
            return
        endif
    endfor
endfunction

" ------------------------------------------------------------
" Close browser
" ------------------------------------------------------------

function! s:Close() abort
    if !get(b:, 'tb_browser', 0)
        echoerr 'TreeBrowse: Not in a tree browser window'
        return
    endif

    close
endfunction

" ------------------------------------------------------------
" Main browser
" ------------------------------------------------------------

function! s:Open() abort

    if get(b:, 'tb_browser', 0)
        echoerr 'TreeBrowse: Already in browser window'
        return
    endif

    " Read source buffer without modifying it.
    let l:source = getline(1, '$')
    let l:parsed = s:ParseTree(l:source)

    if empty(l:parsed)
        echoerr 'TreeBrowse: No tree structure found'
        return
    endif

    let l:nodes = l:parsed.nodes
    let l:display = []
    let l:line_map = {}

    " Prepare display lines.
    for l:i in range(0, len(l:nodes) - 1)

        let l:node = l:nodes[l:i]

        let l:node.line = l:i + 1
        let l:node.end_line = l:node.end_index + 1

        call add(l:display, l:node.prefix . l:node.name)

        let l:line_map[string(l:node.line)] = l:i
    endfor

    " Preserve summary at the bottom.
    if !empty(l:parsed.summary)
        call add(l:display, '')
        call add(l:display, l:parsed.summary)
    endif

    " Open a vertical split.
    vnew

    setlocal buftype=nofile
    setlocal bufhidden=wipe
    setlocal noswapfile
    setlocal nobuflisted
    setlocal nowrap
    setlocal nonumber
    setlocal norelativenumber
    setlocal foldmethod=manual
    setlocal foldcolumn=1
    setlocal foldenable
    setlocal foldnestmax=20

    " Give each browser buffer a unique name.
    let l:name = '[TreeBrowse]'
    let l:n = 1

    while bufnr(l:name) != -1
        let l:name = '[TreeBrowse-' . l:n . ']'
        let l:n += 1
    endwhile

    execute 'file ' . fnameescape(l:name)

    call setline(1, l:display)

    let b:tb_browser = 1
    let b:tb_nodes = l:nodes
    let b:tb_line_to_node = l:line_map

    " Create nested folds, deepest first.
    for l:i in reverse(range(0, len(l:nodes) - 1))

        let l:node = l:nodes[l:i]

        if l:node.has_fold
            execute 'silent ' . l:node.line . ','
                        \ . l:node.end_line . 'fold'
        endif
    endfor

    " Initial expansion level.
    let &l:foldlevel = g:tree_browse_initial_foldlevel

    setlocal nomodifiable

    " --------------------------------------------------------
    " Buffer-local mappings
    " --------------------------------------------------------

    nnoremap <silent><buffer> <Space>
                \ :<C-U>call <SID>Toggle()<CR>

    nnoremap <silent><buffer> l
                \ :<C-U>call <SID>Right()<CR>

    nnoremap <silent><buffer> h
                \ :<C-U>call <SID>Left()<CR>

    nnoremap <silent><buffer> <Right>
                \ :<C-U>call <SID>Right()<CR>

    nnoremap <silent><buffer> <Left>
                \ :<C-U>call <SID>Left()<CR>

    nnoremap <silent><buffer> q
                \ :<C-U>call <SID>Close()<CR>

    echo 'TreeBrowse: Ready'
endfunction

" ------------------------------------------------------------
" User commands
" ------------------------------------------------------------

command! TreeBrowseView call <SID>Open()
command! TreeBrowseClose call <SID>Close()
