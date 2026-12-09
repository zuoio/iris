import { computeSize } from "../shared/constants";
import { isAppError } from "./errors";
import { ProviderStore } from "./providerStore";
import { LibraryStore } from "./store";
import { StudioStore } from "./studioStore";
import { requestImage } from "./upstream";

export class GenerationWorker {
  private preparing = new Set<string>();

  constructor(private readonly studio: StudioStore, private readonly providers: ProviderStore,
    private readonly library: LibraryStore) {}

  start(): void {
    this.studio.recover();
    this.kick();
    setInterval(() => this.kick(), 1_000).unref();
    setInterval(() => this.studio.pruneDispatches(), 60_000).unref();
  }

  kick(): void {
    for (const { providerId } of this.studio.queuedProviders()) {
      if (this.preparing.has(providerId)) continue;
      this.preparing.add(providerId);
      void this.drain(providerId).catch(() => console.error("[jobs] Could not advance generation queue"))
        .finally(() => this.preparing.delete(providerId));
    }
  }

  private async drain(providerId: string): Promise<void> {
    for (let job = this.studio.nextJob(providerId); job; job = this.studio.nextJob(providerId)) {
      try {
        const input = this.studio.requestFor(job);
        const initial = this.providers.findForGeneration(providerId, input.model);
        if (!this.studio.hasCapacity(providerId, initial.provider.rpm)) return;
        const references = await this.library.getReferencesForGeneration(input.referenceIds);
        // Check again after reading files: a provider may have been edited or disabled while we waited.
        const provider = this.providers.findForGeneration(providerId, input.model);
        const { size } = computeSize(input.ratio, input.resolution);
        if (!this.studio.claim(job, providerId, provider.provider.rpm)) return;
        const dispatched = job;
        // Do not wait for upstream results before admitting the next request in this provider's window.
        void requestImage({ prompt: input.prompt, model: input.model, size, quality: input.quality, references }, provider)
          .then((result) => this.library.saveGeneratedImage({
            ...input, providerName: provider.provider.name, buffer: result.buffer, revisedPrompt: result.revisedPrompt,
            references: references.map((reference) => reference.publicReference),
          }, (imageId) => this.studio.complete(dispatched, imageId)))
          .catch((error: unknown) => this.recordFailure(dispatched, error))
          .catch(() => console.error("[jobs] Could not persist a generation failure"));
      } catch (error) {
        this.recordFailure(job, error);
      }
    }
  }

  private recordFailure(job: NonNullable<ReturnType<StudioStore["nextJob"]>>, error: unknown): void {
    if (isAppError(error)) {
      this.studio.fail(job, error.message, error.detail);
    } else {
      console.error(`[jobs] Unexpected generation failure (job ${job.seq})`);
      this.studio.fail(job, "生成失败，请确认本地服务正常后重试。");
    }
  }
}
