package main

import (
	"errors"
	"fmt"
	"sync"
)

// ============================================================
// CQRS + HEXAGONAL (Ports & Adapters) — SMALLEST EXAMPLE
// ============================================================
//
// CQRS: Commands (mutate state) and Queries (read state) use
//       separate handlers. The read side can use a totally
//       different model/storage than the write side.
//
// Hexagonal: The domain model (Task) is the "inside".
//   Ports = interfaces the domain needs (e.g. TaskStore).
//   Adapters = concrete implementations (in-memory, postgres, …).
//
// CQRS + Hexagonal complement each other:
//   - Hexagonal walls off the domain from infrastructure.
//   - CQRS splits the domain's API into Command/Query.

// ============================
// DOMAIN (the "inside" — hexagonal core)
// ============================
type Status string

const (
	Todo Status = "todo"
	Done Status = "done"
)

// Task is the aggregate root — it owns its invariants.
type Task struct {
	ID     string
	Title  string
	Status Status
}

func NewTask(id, title string) *Task {
	return &Task{ID: id, Title: title, Status: Todo}
}

func (t *Task) MarkDone() error {
	if t.Status == Done {
		return errors.New("already done")
	}
	t.Status = Done
	return nil
}

// ============================
// PORT — a hexagonal port (interface the domain needs)
// ============================
type TaskStore interface {
	Save(task *Task) error
	Find(id string) (*Task, error)
	All() []*Task
}

// ============================
// ADAPTER — in-memory implementation of the port
// ============================
type InMemoryStore struct {
	mu    sync.RWMutex
	tasks map[string]*Task
}

func NewInMemoryStore() *InMemoryStore {
	return &InMemoryStore{tasks: make(map[string]*Task)}
}

func (s *InMemoryStore) Save(task *Task) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.tasks[task.ID] = task
	return nil
}

func (s *InMemoryStore) Find(id string) (*Task, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()
	t, ok := s.tasks[id]
	if !ok {
		return nil, fmt.Errorf("task %q not found", id)
	}
	return t, nil
}

func (s *InMemoryStore) All() []*Task {
	s.mu.RLock()
	defer s.mu.RUnlock()
	out := make([]*Task, 0, len(s.tasks))
	for _, t := range s.tasks {
		out = append(out, t)
	}
	return out
}

// ============================
// CQRS — COMMAND SIDE (write model)
// ============================
// Commands are plain data objects.
type CreateTaskCmd struct {
	ID    string
	Title string
}
type MarkDoneCmd struct {
	ID string
}

// CommandHandler orchestrates writes using the domain + store.
type CommandHandler struct {
	store TaskStore // ← hexagonal port (swap for postgres etc. without touching domain)
}

func NewCommandHandler(store TaskStore) *CommandHandler {
	return &CommandHandler{store: store}
}

func (h *CommandHandler) CreateTask(cmd CreateTaskCmd) error {
	_, err := h.store.Find(cmd.ID)
	if err == nil {
		return fmt.Errorf("task %q already exists", cmd.ID)
	}
	return h.store.Save(NewTask(cmd.ID, cmd.Title))
}

func (h *CommandHandler) MarkDone(cmd MarkDoneCmd) error {
	task, err := h.store.Find(cmd.ID)
	if err != nil {
		return err
	}
	if err := task.MarkDone(); err != nil {
		return err
	}
	return h.store.Save(task)
}

// ============================
// CQRS — QUERY SIDE (read model)
// ============================
// Queries are also plain data objects.
type GetTaskQuery struct {
	ID string
}
type ListTasksQuery struct{}

type GetTaskResult struct {
	Task *Task
	Err  error
}
type ListTasksResult struct {
	Tasks []*Task
}

// QueryHandler reads from the same store (in real CQRS this would
// be a separate read-optimised DB, e.g. a materialised view).
// The hexagonal port is the same TaskStore, but the query handler
// only calls Find/All — it never mutates.
type QueryHandler struct {
	store TaskStore
}

func NewQueryHandler(store TaskStore) *QueryHandler {
	return &QueryHandler{store: store}
}

func (h *QueryHandler) GetTask(q GetTaskQuery) GetTaskResult {
	task, err := h.store.Find(q.ID)
	return GetTaskResult{Task: task, Err: err}
}

func (h *QueryHandler) ListTasks(ListTasksQuery) ListTasksResult {
	return ListTasksResult{Tasks: h.store.All()}
}

// ============================
// DEMO / RUN
// ============================
func main() {
	store := NewInMemoryStore() // adapter
	cmd := NewCommandHandler(store)
	qry := NewQueryHandler(store)

	// ---- WRITE ----
	fmt.Println("--- sending commands ---")
	must(cmd.CreateTask(CreateTaskCmd{ID: "1", Title: "Understand CQRS"}))
	must(cmd.CreateTask(CreateTaskCmd{ID: "2", Title: "Understand Hexagonal"}))
	must(cmd.MarkDone(MarkDoneCmd{ID: "1"}))

	// ---- READ ----
	fmt.Println("--- sending queries ---")
	r := qry.GetTask(GetTaskQuery{ID: "1"})
	must(r.Err)
	fmt.Printf("  task: %s — %s [%s]\n", r.Task.ID, r.Task.Title, r.Task.Status)

	all := qry.ListTasks(ListTasksQuery{})
	fmt.Println("  all tasks:")
	for _, t := range all.Tasks {
		fmt.Printf("    %s: %s [%s]\n", t.ID, t.Title, t.Status)
	}
	fmt.Println("\nCQRS: commands & queries are separate handlers.")
	fmt.Println("Hexagonal: domain (Task) is inside; store is a swappable adapter.")
}

func must(err error) {
	if err != nil {
		panic(err)
	}
}
