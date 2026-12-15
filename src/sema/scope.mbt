// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
#derive(Eq, @debug.Debug)
pub(all) enum SymbolKind {
  Var
  Param
  Func
  TypeDef
  Module
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct Symbol {
  id : Int32
  name : String
  kind : SymbolKind
  ty_id : Int32
}

///|
priv struct ScopeNode {
  parent : Int32?
  imports : Array[Int32]
  decls : Map[String, Symbol]
}

///|
/// Spoofax-inspired lexical & import Scope Graph for compiler name resolution.
pub struct ScopeGraph {
  priv scopes : Array[ScopeNode]
  priv mut next_sym_id : Int32
}

///|
pub fn ScopeGraph::new() -> ScopeGraph {
  { scopes: [{ parent: None, imports: [], decls: Map([]), }], next_sym_id: 1, }
}

///|
pub fn ScopeGraph::new_scope(
  self : ScopeGraph,
  parent~ : Int32? = Some(0),
) -> Int32 {
  let id = self.scopes.length()
  self.scopes.push({ parent, imports: [], decls: Map([]), })
  id
}

///|
pub fn ScopeGraph::add_import(
  self : ScopeGraph,
  from_scope : Int32,
  to_scope : Int32,
) -> Unit {
  if from_scope >= 0 &&
    from_scope < self.scopes.length() &&
    to_scope >= 0 &&
    to_scope < self.scopes.length() {
    self.scopes[from_scope].imports.push(to_scope)
  }
}

///|
pub fn ScopeGraph::bind(
  self : ScopeGraph,
  scope : Int32,
  name : String,
  kind : SymbolKind,
  ty_id~ : Int32 = 0,
) -> Int32 raise SemaError {
  if scope < 0 || scope >= self.scopes.length() {
    raise SemaError::UnresolvedSymbol("invalid scope id")
  }
  if self.scopes[scope].decls.contains(name) {
    raise SemaError::DuplicateSymbol(name)
  }
  let id = self.next_sym_id
  self.next_sym_id += 1
  self.scopes[scope].decls[name] = { id, name, kind, ty_id, }
  id
}

///|
pub fn ScopeGraph::resolve(
  self : ScopeGraph,
  scope : Int32,
  name : String,
) -> Symbol? {
  let mut cur : Int32? = Some(scope)
  let visited : Map[Int32, Bool] = Map([])
  while true {
    match cur {
      None => return None
      Some(sid) => {
        if sid < 0 || sid >= self.scopes.length() || visited.contains(sid) {
          return None
        }
        visited[sid] = true
        let node = self.scopes[sid]
        match node.decls.get(name) {
          Some(sym) => return Some(sym)
          None => ()
        }
        for imp in node.imports {
          if imp >= 0 && imp < self.scopes.length() {
            match self.scopes[imp].decls.get(name) {
              Some(sym) => return Some(sym)
              None => ()
            }
          }
        }
        cur = node.parent
      }
    }
  }
  None
}
